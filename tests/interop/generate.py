"""Generate local NITF references without importing NFX or MATLAB.

Requires jbpy 0.7.0. Pass --encoder to add lossless OpenJPEG 2.5.4 examples.
Pixel digests cover native samples in MATLAB array order, little endian.
"""

import argparse
import hashlib
import json
import struct
import subprocess
import tempfile
from pathlib import Path

import jbpy


def sha(data):
    return hashlib.sha256(data).hexdigest()


def jpeg2000(pixels, rows, cols, bits, encoder, profile, header):
    # One tile, so the CLI's tile-part order already matches both profiles.
    epje = profile == "EPJE"
    targets = [0.03125, 0.0625, 0.125, 0.25, 0.5, 0.6, 0.7, 0.8, 0.9, 1,
               1.1, 1.2, 1.3, 1.5, 1.7, 2, 2.3, 2.8, 3.5]
    ratios = ",".join([f"{bits / x:.12g}" for x in targets] + ["1"])
    with tempfile.TemporaryDirectory() as tmp:
        raw = Path(tmp) / "plane.raw"
        stream = Path(tmp) / "plane.j2k"
        raw.write_bytes(pixels)
        subprocess.run([
            encoder, "-i", raw, "-o", stream, "-F", f"{cols},{rows},1,{bits},u",
            "-r", ratios, "-n", "6", "-t", "1024,1024", "-mct", "0", "-PLT",
            "-p", "RLCP" if epje else "LRCP", "-GuardBits", "2",
            "-C", "External test image", *(["-TP", "R"] if epje else []),
        ], check=True)
        data = stream.read_bytes()

    # Emit the profile capability and tile length table independently.
    if data[:8] != bytes.fromhex("ff4fff5100290000"):
        raise ValueError("Unexpected JPEG 2000 SIZ")
    pos = 2
    while data[pos:pos + 2] != b"\xff\x90":
        pos += 2 + struct.unpack_from(">H", data, pos + 2)[0]
    first = pos
    lengths = bytearray()
    parts = 6 if epje else 1
    for index in range(parts):
        sot, size, tile, length, number, count = struct.unpack_from(">HHHIBB", data, pos)
        if (sot, size, tile, number, count) != (0xFF90, 10, 0, index, parts):
            raise ValueError("Unexpected tile-part layout")
        if epje:
            lengths.extend(b"\0\0")
        lengths.extend(struct.pack(">I", length))
        pos += length
    if data[pos:] != b"\xff\xd9":
        raise ValueError("Missing JPEG 2000 EOC")
    tlm = struct.pack(">HHBB", 0xFF55, 4 + len(lengths), 0, 96 if epje else 64)
    data = data[:6] + b"\0\2" + data[8:first] + tlm + lengths + data[first:]

    rate = 8 * len(data) / (rows * cols)
    header["COMRAT"].value = f"N{int(10 * rate + 0.5):03d}"
    tre = jbpy.tre_factory("J2KLRA")
    tre["ORIG"].value = 2 if epje else 0
    tre["NLEVELS_O"].value = 5
    tre["NBANDS_O"].value = 1
    tre["NLAYERS_O"].value = 20
    for i, target in enumerate(targets + [rate]):
        tre[f"LAYER_ID{i:03d}"].value = i
        tre[f"BITRATE{i:03d}"].value = target
    header["IXSHDL"].value = 265
    header["IXSHD"].append(tre)
    return data


def make_image(segment, index, spec, encoder):
    rows, cols, bands, bits, profile = spec
    ic = "NC" if profile == "NC" else "C8"
    height, width = (13, 17) if ic == "NC" else (1024, 1024)
    across, down = (cols + width - 1) // width, (rows + height - 1) // height
    name = f"TEST{index}"
    h = segment["subheader"]
    fields = dict(IID1=name, IDATIM="20261014120800", NROWS=rows, NCOLS=cols,
                  IREP="MONO" if bands == 1 else "RGB", ABPP=bits, NICOM=1,
                  ICOM1="Independent pixel reference", IC=ic, NBANDS=bands,
                  NBPR=across, NBPC=down, NPPBH=width, NPPBV=height,
                  NBPP=bits, IDLVL=index)
    for field, value in fields.items():
        h[field].value = value
    for n, label in enumerate("M" if bands == 1 else "RGB", 1):
        h[f"IREPBAND{n:05d}"].value = label

    def sample(row, col, band):
        if row >= rows or col >= cols:
            return 0
        return (251 * row + 37 * col + 103 * band + 19 * index + row * col) % (1 << bits)

    # Hash by column, independently of the row-major wire traversal below.
    expected = b"".join(sample(r, c, b).to_bytes(bits // 8, "little")
                        for b in range(bands) for c in range(cols) for r in range(rows))
    if ic == "NC":
        data = b"".join(sample(y + r, x + c, b).to_bytes(bits // 8, "big")
                        for y in range(0, rows, height) for x in range(0, cols, width)
                        for b in range(bands) for r in range(height) for c in range(width))
    else:
        raw = b"".join(sample(r, c, 0).to_bytes(bits // 8, "big")
                       for r in range(rows) for c in range(cols))
        data = jpeg2000(raw, rows, cols, bits, encoder, profile, h)
    segment["Data"].size = len(data)
    return data, dict(iid1=name, ic=ic, rows=rows, columns=cols, bands=bands, frames=1,
                      abpp=bits, nbpp=bits, pixelClass=f"uint{bits}", pixels=sha(expected),
                      stored=sha(data), profile=profile)


def make_file(path, specs, encoder):
    ntf = jbpy.Jbp()
    header = ntf["FileHeader"]
    header["OSTAID"].value = "JBPY"
    header["NUMI"].value = len(specs)
    segments = ntf["ImageSegments"]
    parts = [make_image(seg, i, spec, encoder)
             for i, (seg, spec) in enumerate(zip(segments, specs, strict=True), 1)]
    ntf.finalize()
    header["FDT"].value = "20261014120900"
    with path.open("wb") as fd:
        ntf.dump(fd)
        for segment, (data, _) in zip(segments, parts, strict=True):
            fd.seek(segment["Data"].get_offset())
            fd.write(data)
    return dict(file=path.name, sha256=sha(path.read_bytes()), ostaid="JBPY",
                texts=0, des=0, images=[item for _, item in parts])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New directory for ignored test data")
    parser.add_argument("--encoder", type=Path, help="Path to opj_compress")
    args = parser.parse_args()
    folder = args.output
    folder.mkdir(parents=True, exist_ok=False)
    files = [make_file(folder / "blocked.ntf", [
        (31, 45, 1, 16, "NC"), (15, 39, 3, 8, "NC"), (3, 4, 1, 8, "NC"),
    ], None)]
    if args.encoder:
        files.append(make_file(folder / "wavelet.ntf", [
            (97, 131, 1, 16, "NPJE"), (89, 109, 1, 8, "EPJE"),
        ], args.encoder))
    manifest = dict(version=1, producer="jbpy", files=files)
    (folder / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n",
                                         encoding="utf-8")


if __name__ == "__main__":
    main()
