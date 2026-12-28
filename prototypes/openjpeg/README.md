# OpenJPEG encoding and decoding

NFX supports experimental, numerically lossless NPJE and EPJE encoding on
Windows using OpenJPEG 2.5.4. Supply an executable or use the optional
[in-memory MEX](#in-memory-mex-backend). Reading an existing file and
rewriting an unchanged codestream require no encoder. See the
[decoder choices](../../READING.md#jpeg2000) for MATLAB and native reads.
Neither encoding path requires Python, GDAL, NITRO or MATLAB Coder.

## Try it

For the executable backend, run [`./tools/setupOpenJPEG.ps1`](../../tools/setupOpenJPEG.ps1)
in PowerShell from the repository root. It downloads the official Windows
x64 release, verifies the pinned SHA-256, extracts it under the ignored
`artifacts/openjpeg/` directory and prints the executable path. Ordinary
toolbox use and testing never download a codec. See
[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md) for the license.

For the prebuilt MEX, follow the [Windows accelerator instructions](../../release/ACCELERATORS.md)
and skip to [Encode and decode](#encode-and-decode).

```matlab
addpath('src', 'examples');
encoder = fullfile(pwd, 'artifacts', 'openjpeg', '2.5.4', ...
    'openjpeg-v2.5.4-windows-x64', 'bin', 'opj_compress.exe');
[file, metrics] = openjpegExample(encoder);
file.write(fullfile('artifacts', 'openjpeg', 'example.ntf'), ...
    Overwrite=true);
disp(metrics)
```

For an existing single frame, use right-justified pixels and 1024-square
blocks. This example supplies a file header and selects EPJE.

```matlab
image = image.compress(encoder, Profile='EPJE');  % Or 'NPJE' (default)
file = nfx.File(header=fileHeader) + image;
file.write('compressed.ntf');
```

`image.compression` exposes the immutable codestream, derived J2KLRA payload,
structural inspection and timings. Native pixels stay in `image.data`.
Compression is eager. Validation and writing reuse the snapshot.
`image.uncompress()` drops the encoding. Replacing or editing pixels
also drops the encoding and its derived TRE. Metadata edits retain the
snapshot. Incompatible block dimensions or justification fail validation.
Attached files retain their value snapshots.

New compression puts J2KLRA last in `tre_records`. An imported J2KLRA
may appear between other TREs. In both cases its reserved ID is zero.
It is derived metadata, excluded from `tre_ids`/`tre_tags`, and cannot be
removed independently. User TRE attachments retain their IDs and order.
The [reader](../../READING.md#jpeg2000) also accepts supported codestreams
with 9–15 bits per component and other layer targets.

## Implemented configuration

- Dense real `uint8` and `uint16` single frames, including RGB and multispectral
  arrays. Both dimensions must be at least 32. Partial edge tiles are supported.
- Native component precision (8 or 16), no component/color transform, no sample
  subsampling, reversible 5–3 wavelet, two guard bits, 64-square codeblocks,
  maximal precincts, zero offsets, and 1024-square tiles.
- Five decompositions/six resolutions and 20 quality layers. The first 19
  targets follow BPJ2K01.20 Table D-17; the final layer retains all coding passes.
  Targets may be unattainable on small or highly compressible imagery. J2KLRA
  records the requested targets and the achieved final codestream bitrate.
- NPJE uses LRCP, one tile-part per tile and one TLM with implicit tile indices.
  NFX limits NPJE to 16,382 tiles following Table D-13's single-TLM form,
  despite broader multiple-TLM language elsewhere.
- EPJE uses RLCP, one tile-part per resolution per tile, then physically orders
  all lowest-resolution tiles before all next-resolution tiles. TLM entries use
  explicit two-byte tile indices and four-byte lengths. Up to 65,535 tiles are
  admitted; very large images have not been exercised.
- EPJE admits at most 3,276 bands: each part has 20 packets per band, and one
  PLT can hold at most 65,532 packet-length bytes. Variable-length entries can
  impose a stricter data-dependent limit. The encoder output is rejected if
  its packet lengths need multiple PLTs. The NPJE component bound is 16,384.
- OpenJPEG output from either backend has its TLMs rebuilt and its Rsiz set to
  Profile-1 only after the bounded coding configuration is checked. Whole
  tile-parts are copied; entropy-coded bytes are not recompressed.
- Each NITF image stores one raw codestream with `IC=C8`, derived `LI`, `COMRAT`
  and original-encoding J2KLRA (`ORIG=0` or `2`). JPEG 2000 requires
  `ABPP=NBPP=codestream precision`; uncompressed images retain value-based ABPP.
  Mixed compressed/uncompressed image segments and text segments are supported.

## Validation and limits

```matlab
results = runTests(OpenJPEG=encoder, Coverage=true);
```

Without `OpenJPEG=encoder` or `NFX_OPENJPEG`, the runner excludes tests
tagged `OpenJPEG`. The in-memory gateway has a [separate option](#tests-and-timing).
Codec checks use an independent marker parser, corrupted markers, exact
`imread` and `nitfread` round trips, multiband and edge cases, reduced
resolutions, snapshot edits and mixed segments. See the [coverage guide](../../tests/README.md#coverage-review)
for measured results and the options used to reproduce them.

`nfx.JPEG2000.inspect(bytes, profile)` checks marker lengths, tile-part
boundaries, TLM indices and lengths, PLT packet coverage and counts, and
physical ordering for the supported profiles. It does not decode entropy
data, prove rate-control targets or certify general JPEG 2000 conformance.

If the executable reports `nfx:OpenJPEGRawLayout` for valid dimensions,
use `image.compress(Backend='mex', Profile='EPJE')` or select NPJE and omit
the executable path. The MEX bypasses the OpenJPEG 2.5.4 command-line raw
input check that can reject some combinations of dimensions and precision.

Single motion frames may carry `.M` categories and MTIMSA timing. Collections
can reuse these C8 snapshots during planning and writing. See
[compressed collections](../../README.md#compressed-motion-frames).
`MemoryWarningBytes` on `compress` or `nfx.JPEG2000` defaults to 4 GiB and warns
without blocking when the estimated buffers exceed that threshold. The estimate
includes two native-size buffers and, for MEX, its int32 component arrays.
Additional tile and packet workspace and compressed output can increase
peak memory. Set `MemoryWarningBytes=Inf` to silence this warning.

Lossy or visually lossless encoding, multi-frame compressed segments (CB/MB),
IMODE X, masks, arbitrary codestream import and heterogeneous component
precision are outside the encoder's scope. The SNIP validator rejects C8.
Collection support covers original-resolution NC and the documented
single-frame NPJE/EPJE C8 configuration. The host encoder is outside the
MATLAB Coder scope.

Both encoders default to one thread. Use `Threads=N` for a positive integer
thread count. Executable input is staged in row chunks. Native pixels
and compressed bytes remain in MATLAB memory, with both codestream copies
present during normalization. Executable `temporary_bytes` counts the raw
input plus encoder output, excluding the installed codec and destination
NITF. Encoder timings exclude raw staging and executable version checks.

## In-memory MEX backend

The OpenJPEG MEX accepts and returns MATLAB arrays directly. It stages no
raw pixels or codestream files and launches no external codec process.
It uses the same profile settings, structural validation, normalization,
J2KLRA derivation and compression snapshots as the executable backend.
The [native reader](../../native/README.md) is a separate decode gateway.

### Build once

Skip this step if you installed the prebuilt gateway. To build from source,
install Microsoft Visual C++ 2022 Build Tools with its C++ workload and
CMake tools on 64-bit Windows. Select the compiler using `mex -setup C++`.
Run the build from the repository root in MATLAB.

```matlab
binary = buildOpenJPEGMex;
```

The [build script](../../tools/buildOpenJPEG.ps1) verifies OpenJPEG 2.5.4
source against SHA-256
`1048d084b89ac1587e3b0dca00b863a757fed2bc1804c6355eb4bce9090356b7`.
It builds a Release static library with CMake. The MATLAB build produces
`src/+nfx/+internal/openjpegMex.mexw64`. Select a separate CMake executable
with `buildOpenJPEGMex(CMake='C:/path/to/cmake.exe')`.
The build makes no persistent MATLAB path changes. As with ordinary NFX use,
add only `src` to the MATLAB path using the Set Path GUI if desired.
Generated source/build files and the MEX binary remain ignored by Git.

OpenJPEG is statically linked: the built MEX needs no OpenJPEG executable or
DLL at runtime. A compatible Microsoft Visual C++ runtime is still required.
For redistribution, include [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).
The build targets MATLAB R2023b+ and has been exercised on R2026a Update 4 with
MSVC 2022. Other MATLAB releases/compiler combinations have not been tested.
This host codec path is outside the MATLAB Coder compatibility goal.

### Encode and decode

```matlab
image = image.compress(Backend='mex', Profile='EPJE', Threads=4);

packed = nfx.JPEG2000(pixels, Backend='mex', Profile='NPJE', Threads=4);
restored = nfx.JPEG2000.decode(packed.codestream, Backend='mex', Threads=4);

[file, ok, status] = nfx.File.read('capture.ntf', readAll=true, ...
    JPEG2000Backend='mex', JPEG2000Threads=4);
```

For encoding, `Backend='auto'` preserves an explicitly supplied executable
path; without a path it selects MEX. Thus `image.compress(encoder)` retains
its original meaning, while `image.compress()` uses the optional MEX.
Explicit `Backend='mex'` requires omitting the executable path.

For decoding, `Backend='auto'` (or `JPEG2000Backend` on readers) prefers
the [native reader](../../native/README.md), then this MEX, then MATLAB.
Force `'matlab'` for MATLAB or `'mex'` for this adapter. MEX decoding
defaults to four threads and encoding defaults to one.
Automatic selection skips absent or unloadable binaries and checks
the adapter's OpenJPEG 2.5.4 version before decoding. File and segment
reads with explicit `'mex'` report `MissingDependency` if that check fails.
An error from a selected decoder ends the read without a retry.
Standalone `decode` validates the supported NPJE
or EPJE structure and automatically identifies its progression order.

For [`ImageSegment.readRegion`](../../READING.md#read-a-region-or-overview),
the adapter uses OpenJPEG's resolution and decode-area controls in memory.
Automatic selection skips older builds that lack the requested operation.
An explicit `'mex'` request returns `MissingDependency` in that case.
Install a compatible gateway or rebuild with `buildOpenJPEGMex()`.

Thread counts affect performance differently by image and machine.
`metrics.temporary_bytes` measures disk staging and is zero for the MEX.
Measure RAM separately.

### Tests and timing

From the checkout root, use the executable path from [setup](#try-it) and
a supported pixel array. Add `src` and `examples` to the MATLAB path.

```matlab
results = runTests(OpenJPEGMex=true, OpenJPEG=encoder);
timings = benchmarkOpenJPEGMex(pixels, encoder, Profile='EPJE', Threads=4);
observations = observeOpenJPEG(encoder);
```

`OpenJPEGMex=true` enables the MEX tests. Supplying the executable as
well enables cross-checks between backends. The [large collection tests](../../tests/README.md#opt-in-large-compressed-collection)
also require `LargeData=true`.

[`benchmarkOpenJPEGMex`](../../examples/benchmarkOpenJPEGMex.m) verifies
exact pixels and uses warmed `timeit` calls to compare the executable
encoder and MATLAB decoder with single- and multithreaded MEX calls.
It records encode time, decode time and disk staging for the input array.
Repeat with `Profile='NPJE'` to compare progression orders.

[`observeOpenJPEG`](../../examples/observeOpenJPEG.m) runs the executable
on monochrome and RGB ramps and five-band random noise. It reports
codestream sizes, elapsed times, temporary disk bytes and changes in
MATLAB memory. These measurements exclude transient memory peaks and
the external encoder's memory. Ramps compress unusually well and lossless
encoding can expand noise. Measure representative imagery on the target
machine before selecting a backend or thread count.

## References

- BPJ2K01.20, 27 October 2023, Table 8-2/8-3 and Appendices D/E.
- STDI-0002 Volume 1 Appendix Y, administrative update 2 July 2024.
- [OpenJPEG 2.5.4 release](https://github.com/uclouvain/openjpeg/releases/tag/v2.5.4).
- [Pinned encoder source and options](https://github.com/uclouvain/openjpeg/blob/v2.5.4/src/bin/jp2/opj_compress.c).

The Windows executable archive has SHA-256
`655f6111449da83f5424f76d74873116bc01ce50cc10361d2b0b4667c3e5e8c3`.
