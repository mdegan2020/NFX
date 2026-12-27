"""Verify a pinned set of external reader boundary cases.

Only use --download when network access is desired. No NFX or GDAL runtime
is involved in preparing the files. The expected diagnostics describe this
reader's supported subset. They do not adjudicate the files' conformance.
"""

import argparse
import hashlib
import json
from pathlib import Path
import urllib.request


BASE = ("https://raw.githubusercontent.com/OSGeo/gdal/"
        "9d56dce6ba0888820be8eb73fc503a49bfd8cc0d/autotest/gdrivers/data/nitf/")
SAMPLES = [
    ("SENSRB_TRE.ntf", "a59239167a5509891bab8c1f2f5ed5426118e9bc4b61726cfeea92b9d5775ca5",
     "MalformedFile", 846),
    ("U_0002A.NTF", "ee8a3ecc0768bbc216eaa56336f7597f1f848716e701b69151c36e1be8a56c89",
     "UnsupportedFeature", 0),
    ("U_0006A.NTF", "ea49ba24dfa8cdfd0e81e59542818730efd106b5245213ce301a5c6f0332a3e4",
     "MalformedFile", 354),
    ("U_1050A.NTF", "d290ea33363182fa44ca143ddea738470954473e20ea590c07b4bbd40fdf2c62",
     "UnsupportedFeature", 0),
    ("U_4017A.NTF", "c18ae07f6612a669a64943378e3d0e15cab75ba7cc8ee723141885e4f028678d",
     "UnsupportedFeature", 0),
    ("i_3034c.ntf", "8f4862b01d5ff063b12e0cf5695fbf0142f3945f8402e90931df45ccb1cafe52",
     "UnsupportedFeature", 753),
    ("i_3034f.ntf", "e396fdc83d25912dd6df4908259eb231e1231f61286ce03cd4a5b666b7f2506f",
     "UnsupportedFeature", 753),
    ("rgb.ntf", "8fe5a3067f73d125938c9038d1c7b107d678f8ea9dda94fc6145b0cf92d6a12d",
     "MalformedFile", 929),
    ("sar_sicd.ntf", "e3db831f01df2b0e408f21c424a6d228802f6ca7e355ce15b9368d947f5b7727",
     "MalformedFile", 0),
    ("test_jp2_ecw33.ntf", "cc2e868e1b4bb9878703333090d60a5cfa6101ae231fc3bab4233549c154f5ed",
     "MalformedFile", None),
    ("two_images_jp2.ntf", "e36dea5c480533914e1ddd5f02e03f1085634b6754fe9d7f4885e09faffcc746",
     "MalformedFile", None),
    ("two_images_jpeg.ntf", "9682104887f7738231f0bcd10712d819e46d4f38b8c74007c53c6da131f1f647",
     "UnsupportedFeature", 1634),
    ("valid_udid.ntf", "0b8005c6baf131e38b601c9c0a3158abb2658b0dc687940db4eebc870aa97ddc",
     "UnsupportedFeature", 0),
    ("i_6130a_truncated.ntf", "e2a61f74df61be00b4ffca5156e007a37b9c223d7006affd414969e45079ffda",
     "MalformedFile", 0),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Directory of ignored test data")
    parser.add_argument("--download", action="store_true", help="Retrieve missing files")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    files = []
    for name, sha, code, offset in SAMPLES:
        path = args.output / name
        if not path.exists() and args.download:
            with urllib.request.urlopen(BASE + name, timeout=30) as source:
                data = source.read()
            if hashlib.sha256(data).hexdigest() != sha:
                raise ValueError(f"Download digest mismatch for {name}")
            with path.open("xb") as output:
                output.write(data)
        if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
            raise ValueError(f"Local digest mismatch for {name}")
        case = dict(file=name, sha256=sha, expect="reject", stage="metadata", code=code)
        if offset is not None:
            case["offset"] = offset
        files.append(case)
    manifest = dict(version=2, producer=BASE, files=files)
    path = args.output / "manifest.json"
    if path.exists():
        if json.loads(path.read_text(encoding="utf-8")) != manifest:
            raise ValueError(f"Existing manifest disagrees with pinned samples: {path}")
        return
    with path.open("x", encoding="utf-8") as output:
        json.dump(manifest, output, indent=2)
        output.write("\n")


if __name__ == "__main__":
    main()
