"""Generate local NITF references without importing NFX or MATLAB.

Requires jbpy 0.7.0. Pass --encoder for OpenJPEG or --cjpeg for libjpeg-turbo.
Pixel digests cover native samples in MATLAB array order, little endian.
"""

import argparse
import hashlib
import io
import json
import struct
import subprocess
import tempfile
from pathlib import Path

import jbpy
from jbpy.image_data import MaskTable


def sha(data):
    return hashlib.sha256(data).hexdigest()


def jpeg2000(pixels, rows, cols, bits, encoder, profile, header):
    epje = profile == "EPJE"
    targets = [0.03125, 0.0625, 0.125, 0.25, 0.5, 0.6, 0.7, 0.8, 0.9, 1,
               1.1, 1.2, 1.3, 1.5, 1.7, 2, 2.3, 2.8, 3.5]
    ratios = ",".join([f"{bits / x:.12g}" for x in targets] + ["1"])
    with tempfile.TemporaryDirectory() as tmp:
        # PGM MAXVAL communicates non-byte-aligned component precision.
        raw = Path(tmp) / "plane.pgm"
        stream = Path(tmp) / "plane.j2k"
        raw.write_bytes(f"P5\n{cols} {rows}\n{(1 << bits) - 1}\n".encode("ascii") + pixels)
        subprocess.run([
            encoder, "-i", raw, "-o", stream,
            "-r", ratios, "-n", "6", "-t", "1024,1024", "-mct", "0", "-PLT",
            "-p", "RLCP" if epje else "LRCP", "-GuardBits", "2",
            "-C", "External test image", *(["-TP", "R"] if epje else []),
        ], check=True)
        data = stream.read_bytes()

    # Emit the profile capability and tile length table independently.
    if data[:8] != bytes.fromhex("ff4fff5100290000") or data[42] != bits - 1:
        raise ValueError("Unexpected JPEG 2000 SIZ")
    pos = 2
    while data[pos:pos + 2] != b"\xff\x90":
        pos += 2 + struct.unpack_from(">H", data, pos + 2)[0]
    first = pos
    tiles = ((rows + 1023) // 1024) * ((cols + 1023) // 1024)
    payloads = {}
    parts = 6 if epje else 1
    for _ in range(parts * tiles):
        sot, size, tile, length, number, count = struct.unpack_from(">HHHIBB", data, pos)
        if ((sot, size, count) != (0xFF90, 10, parts) or tile >= tiles
                or number >= parts or (number, tile) in payloads or length < 14):
            raise ValueError("Unexpected tile-part layout")
        payloads[number, tile] = data[pos:pos + length]
        pos += length
    if data[pos:] != b"\xff\xd9":
        raise ValueError("Missing JPEG 2000 EOC")
    # EPJE interleaves the tiles at each resolution, including edge tiles.
    lengths = bytearray()
    body = bytearray()
    for (_, tile), payload in sorted(payloads.items()):
        if epje:
            lengths.extend(struct.pack(">H", tile))
        lengths.extend(struct.pack(">I", len(payload)))
        body.extend(payload)
    tlm = struct.pack(">HHBB", 0xFF55, 4 + len(lengths), 0, 96 if epje else 64)
    data = data[:6] + b"\0\2" + data[8:first] + tlm + lengths + body + data[pos:]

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


def mask_table(header, bits, fill, chunks, padded):
    table = MaskTable("data", header)
    size = (bits + 7) // 8
    table["TPXCDLNTH"].value = bits
    table["TPXCD"].value = fill.to_bytes(size, "big")
    table["BMRLNTH"].value = 4
    table["TMRLNTH"].value = 4
    table["IMDATOFF"].value = 10 + size + len(chunks) * 8
    cursor = 0
    for i, block in enumerate(chunks):
        table[table.bmr_name(i, 0)].value = cursor if block else 0xFFFFFFFF
        table[table.tmr_name(i, 0)].value = cursor if i in padded else 0xFFFFFFFF
        cursor += len(block)
    out = io.BytesIO()
    table.dump(out)
    return out.getvalue()


def predictive(sample, rows, cols, height, width, bands, bits, encoder, omitted):
    across = (cols + width - 1) // width
    down = (rows + height - 1) // height
    color = int(bands == 3)
    app6 = struct.pack(">HH5sHcHH9BH", 0xFFE6, 25, b"NITF\0", 512,
                       b"P" if color else b"B", across, down, color,
                       bits, 0, 14, 0, color, bits, 1, 1, 0)
    chunks = []
    first = True
    with tempfile.TemporaryDirectory() as tmp:
        raw = Path(tmp) / "block.pnm"
        stream = Path(tmp) / "block.jpg"
        for y in range(0, rows, height):
            for x in range(0, cols, width):
                if len(chunks) in omitted:
                    chunks.append(b"")
                    continue
                pixels = b"".join(sample(y + r, x + c, b).to_bytes((bits + 7) // 8, "big")
                                  for r in range(height) for c in range(width)
                                  for b in range(bands))
                header = f"P{5 + color}\n{width} {height}\n{2 ** bits - 1}\n"
                raw.write_bytes(header.encode("ascii") + pixels)
                # More than one row per interval exercises each predictor
                # after the mandatory horizontal prediction on its first row.
                restart = len(chunks) % 3
                subprocess.run([
                    encoder, "-lossless", str(1 + len(chunks) % 7),
                    "-precision", str(bits),
                    *(["-restart", str(restart + 1)] if restart else []),
                    *(["-rgb"] if color else []), "-outfile", stream, raw,
                ], check=True)
                data = stream.read_bytes()
                if data[:2] != b"\xff\xd8" or data[-2:] != b"\xff\xd9":
                    raise ValueError("Expected one complete JPEG stream")
                pos = 2
                while data[pos:pos + 2] in (b"\xff\xe0", b"\xff\xee"):
                    pos += 2 + struct.unpack_from(">H", data, pos + 2)[0]
                chunks.append(data[:2] + (app6 if first else b"") + data[pos:])
                first = False
    return chunks


def make_image(segment, index, spec, encoder):
    rows, cols, bands, bits, profile = spec
    ic = "C8" if profile in ("NPJE", "EPJE") else profile
    height, width = (1024, 1024) if ic == "C8" else (13, 17)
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
    if ic in ("C5", "M5"):
        h["COMRAT"].value = "00.0"
        h["IMODE"].value = "P" if bands == 3 else "B"
    for n, label in enumerate("M" if bands == 1 else "RGB", 1):
        h[f"IREPBAND{n:05d}"].value = label

    masked = ic == "M5"
    omitted = {0, across * down - 1} if masked else set()
    padded = {1, across} if masked else set()
    fill = (1 << bits) - 1

    def is_pad(row, col):
        block = (row // height) * across + col // width
        return block in omitted or (block in padded and row % height == col % width)

    def sample(row, col, band):
        if row >= rows or col >= cols:
            return 0
        if masked and is_pad(row, col):
            return fill
        limit = fill if masked else 1 << bits
        return (251 * row + 37 * col + 103 * band + 19 * index + row * col) % limit

    # Hash by column, independently of the row-major wire traversal below.
    size = (bits + 7) // 8
    expected = b"".join(sample(r, c, b).to_bytes(size, "little")
                        for b in range(bands) for c in range(cols) for r in range(rows))
    if ic == "NC":
        data = b"".join(sample(y + r, x + c, b).to_bytes(bits // 8, "big")
                        for y in range(0, rows, height) for x in range(0, cols, width)
                        for b in range(bands) for r in range(height) for c in range(width))
    elif ic in ("C5", "M5"):
        chunks = predictive(sample, rows, cols, height, width, bands, bits, encoder, omitted)
        prefix = mask_table(h, bits, fill, chunks, padded) if masked else b""
        data = prefix + b"".join(chunks)
    else:
        raw = b"".join(sample(r, c, 0).to_bytes(size, "big")
                       for r in range(rows) for c in range(cols))
        data = jpeg2000(raw, rows, cols, bits, encoder, profile, h)
    segment["Data"].size = len(data)
    ref = dict(iid1=name, ic=ic, rows=rows, columns=cols, bands=bands, frames=1,
               abpp=bits, nbpp=bits, pixelClass=f"uint{8 * size}", pixels=sha(expected),
               stored=sha(data), profile=profile)
    if masked:
        ref["padMask"] = sha(bytes(is_pad(r, c) for c in range(cols) for r in range(rows)))
    return data, ref


def make_file(path, specs, encoder):
    ntf = jbpy.Jbp()
    header = ntf["FileHeader"]
    header["OSTAID"].value = "JBPY"
    header["NUMI"].value = len(specs)
    segments = ntf["ImageSegments"]
    parts = [make_image(seg, i, spec, encoder[spec[-1]] if isinstance(encoder, dict)
                        else encoder)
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
    parser.add_argument("--cjpeg", type=Path, help="Path to libjpeg-turbo 3.2.2 cjpeg")
    args = parser.parse_args()
    folder = args.output
    folder.mkdir(parents=True, exist_ok=False)
    files = [make_file(folder / "blocked.ntf", [
        (31, 45, 1, 16, "NC"), (15, 39, 3, 8, "NC"), (3, 4, 1, 8, "NC"),
    ], None)]
    if args.encoder:
        files.append(make_file(folder / "wavelet.ntf", [
            (97, 131, 1, 16, "NPJE"), (89, 109, 1, 8, "EPJE"),
            (43, 1031, 1, 16, "NPJE"), (1025, 45, 1, 8, "EPJE"),
            (45, 1031, 1, 11, "NPJE"), (1025, 47, 1, 11, "EPJE"),
        ], args.encoder))
    if args.cjpeg:
        files.append(make_file(folder / "predictive.ntf", [
            (27, 39, 1, 8, "C5"), (14, 31, 1, 10, "C5"),
            (31, 40, 1, 12, "C5"), (9, 13, 1, 14, "C5"),
            (35, 38, 1, 16, "C5"), (19, 29, 3, 8, "C5"),
        ], args.cjpeg))
        files.append(make_file(folder / "masked.ntf", [
            (27, 39, 1, 12, "M5"), (19, 29, 3, 8, "M5"),
            (31, 40, 1, 16, "M5"),
        ], args.cjpeg))
    if args.encoder and args.cjpeg:
        files.append(make_file(folder / "mixed.ntf", [
            (22, 29, 1, 10, "C5"), (49, 1027, 1, 8, "EPJE"), (29, 38, 3, 8, "NC"),
            (34, 45, 1, 16, "M5"), (1037, 57, 1, 16, "NPJE"),
        ], {"C5": args.cjpeg, "M5": args.cjpeg, "NC": None,
            "NPJE": args.encoder, "EPJE": args.encoder}))
    manifest = dict(version=1, producer="jbpy", files=files)
    (folder / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n",
                                         encoding="utf-8")


if __name__ == "__main__":
    main()
