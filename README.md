# NFX — NITF File eXchange

A MATLAB toolbox for constructing, reading, and writing NITF files through a compact object-oriented API in the `nfx` namespace.

**[Download NFX 1.0.0](https://github.com/mdegan2020/NFX/releases/tag/v1.0.0)** · [Install](#installation) · [MATLAB guide](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-MATLAB-Guide.pdf) · [TRE catalog](TRE_SUPPORT.md#catalog) · [Release notes](RELEASE_NOTES.md)

NFX reads and writes unclassified NITF 2.1 files with multiple images,
text segments and data extension segments (DESs). The default read returns
metadata and leaves image pixels on disk. The uncompressed writer accepts
dense real `uint8` and `uint16` samples in MONO, RGB or MULTI images. Blocks
default to 1024 × 1024 with zero padding at partial edges. See the
[image storage table](#tests-and-limits) for compressed formats.

The [MATLAB TRE catalog](TRE_SUPPORT.md#catalog) lists every concrete tagged
record extension, its purpose and the owners with typed lookups. It covers
[placement and continuations](TRE_SUPPORT.md#placement-and-special-handling),
[quality masks and cloud grids](TRE_SUPPORT.md#quality-and-cloud-images) and
[validation limits](TRE_SUPPORT.md#validation-boundaries). NFX derives
`TRE_OVERFLOW` DESs for oversized metadata areas and preserves
[unknown tags](READING.md#unknown-tres) as opaque payloads.

NFX targets MATLAB R2023b and newer. The release was tested on R2026a.
Reading and uncompressed writing work in base MATLAB. The regression suite
uses Image Processing Toolbox for independent MathWorks reader checks.
NFX requires neither GDAL nor NITRO.

## Installation

Choose one library package. Both include the examples and seven manuals.

- **[MATLAB toolbox](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0.mltbx)** — Open the file in MATLAB and choose Install.
- **[Source ZIP](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0-source.zip)** — Extract the archive. In MATLAB, use Home, Set Path, Add Folder to add only `src`. This package includes the C++17 sources and native build tools.

Open [Getting Started](examples/nfxGettingStarted.m) in the Editor and
click Run to write an image, read a region and check the original samples.
See the [installation guide](release/INSTALL.md) for updates and removal.

For faster reads and in-memory JPEG2000 encoding on Windows x64, extract
the optional [accelerators](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0-win64.zip)
separately. Add their `src` folder alongside the library. Removing this
path and restarting MATLAB restores source-only use. See the
[Windows instructions](release/ACCELERATORS.md) and [SHA-256 checksums](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/SHA256SUMS).

### Version and compatibility

```matlab
v = nfx.version();               % MATLAB implementation, no binary probes
[v, builds] = nfx.version();     % Also check the two optional gateways
disp(builds.reader)
disp(builds.openjpeg)
```

For this release, expect `v` to be `'1.0.0'`. Each gateway
reports `available`, its NFX `version` and `info` (reader ABI or OpenJPEG
version). An empty version identifies an unavailable build or a compatible
older gateway without version reporting. Rebuild mismatched binaries
before comparing results.

The [1.x compatibility policy](manuals/NFX-Requirements.tex) covers the
documented MATLAB and C++17 source APIs. Keep the original NITF files
for long-term storage. Saved MATLAB objects can retain source paths and
private state. [Portable platform checks](tests/platform/README.md)
separate MATLAB release testing from generated-code execution. The
R2023b target and licensed Coder compilation still need confirmation.

The optional [OpenJPEG encoder](prototypes/openjpeg/README.md) creates
lossless NPJE or EPJE JPEG 2000 segments on Windows, including single-frame
motion segments. Choose the OpenJPEG 2.5.4 executable or the
[in-memory MEX backend](prototypes/openjpeg/README.md#in-memory-mex-backend).
The MEX supports encoding and decoding. New compression uses 8 or 16 bits.
The [reader](READING.md#jpeg2000) also handles compatible unsigned C8 inputs
with 9–15 bits per component. Rewriting preserved codestreams needs no encoder.
The experimental encoder is outside the MATLAB Coder goal. The selected SNIP
profile excludes compressed images. MIE collections support the documented
C8 configuration. See [codec tests](prototypes/openjpeg/README.md#tests-and-timing)
for both backends.

## Offline browser metadata

[NFX Web](web/README.md) is a separately versioned JavaScript and
WebAssembly package for metadata-only access to NITF 2.1 files. It
indexes segment and TRE ranges, follows TRE overflow and decodes
selected image SENSRB attachments across physical records. It uses
bounded Blob slices and skips pixels. See the [integration guide](web/USAGE.md)
and [TypeScript declarations](web/index.d.ts). Run
`python web/package_reader.py` with the documented local toolchain
to build an offline kit with an inspector, worker, module, tests and
synthetic files. The MATLAB toolbox has no web runtime dependency.

## Technical manuals

All eight PDFs are available on the
[release page](https://github.com/mdegan2020/NFX/releases/tag/v1.0.0).
To rebuild them from LaTeX, run `python manuals/build.py` at the checkout
root with Python 3.10+ and pdfLaTeX on PATH. The local copies appear in
`output/pdf/`. See the [changelog](CHANGELOG.md) and
[release build procedure](release/README.md).

| Task | LaTeX source | Release PDF |
| --- | --- | --- |
| Check supported behavior and acceptance criteria | [Software requirements](manuals/NFX-Requirements.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Requirements.pdf) |
| Work with files, images, metadata and collections | [MATLAB API user guide](manuals/NFX-MATLAB-Guide.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-MATLAB-Guide.pdf) |
| Decode image payloads with the standalone C++17 reader | [Native API user guide](manuals/NFX-Native-Guide.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Native-Guide.pdf) |
| Install MATLAB sources, build optional codecs and compile the manuals | [Build and installation](manuals/NFX-Build.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Build.pdf) |
| Verify the MATLAB API and fallback | [MATLAB test plan](manuals/NFX-MATLAB-Test-Plan.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-MATLAB-Test-Plan.pdf) |
| Verify the C++ reader and gateway | [Native test plan](manuals/NFX-Native-Test-Plan.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Native-Test-Plan.pdf) |
| Reproduce and interpret the measurements | [Unit test coverage](manuals/NFX-Coverage.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Coverage.pdf) |
| Integrate and qualify the offline metadata reader | [NFX Web](manuals/NFX-Web.tex) | [PDF](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Web.pdf) |

The standard build needs no test reports. To include measured results,
follow the coverage volume and run `python manuals/build.py --coverage`
after generating the MATLAB and native reports for the checkout.

## Example

Run from the repository root. These pixels, dates, and RPC parameters are **synthetic demonstration data**, not a fitted camera model.

```matlab
addpath('src');
pixels = reshape(uint16(1001:1035), 5, 7);

rpc = nfx.RPC00B(line_off=2, samp_off=3, lat_off=0, long_off=0, ...
    height_off=0, line_scale=2, samp_scale=3, lat_scale=1, ...
    long_scale=1, height_scale=100, ...
    line_num_coeff=[0 0 1 zeros(1, 17)], ...
    line_den_coeff=[1 zeros(1, 19)], ...
    samp_num_coeff=[0 1 zeros(1, 18)], ...
    samp_den_coeff=[1 zeros(1, 19)]);

image = nfx.ImageSegment(pixels, header=nfx.ImageHeader( ...
    iid1='DEMO', idatim='20260915120000', isclas='U', ...
    irep='MONO', icat='VIS'));
image = image + rpc;
file = nfx.File(header=nfx.FileHeader(ostaid='NFXDEMO', ...
    fdt='20260915120100', fsclas='U', ftitle='Synthetic example')) + image;

report = file.validate();
assert(report.valid);
file.write('example.ntf');
```

## Reading

The default installation needs only the MATLAB source for reading.
For the optional C++ reader, see [native build and tests](native/README.md)
and [backend selection](READING.md#decoder-selection).

```matlab
[file, ok, status] = nfx.File.read('example.ntf');
if ok
    pixels = file.images(1).data;
    [rpc, found] = file.images(1).RPC00B;
else
    fprintf('%s: %s\n', status.code, status.message);
end
```

The bounded reader supports native still and motion pixels, multiple images,
text, TREs, wrappers, overflow, generic and typed sensor DESs, lossless
NPJE/EPJE, and [C5 and M5 predictive JPEG](READING.md#predictive-lossless-jpeg)
segments. Use `image.padMask()` to identify missing or padded M5 pixels.
Use `Backend="matlab"` to select MATLAB explicitly. The default
prefers a compatible MEX for the requested operation and otherwise uses
MATLAB. A decode error ends the read. The optional native
reader can decode several [JPEG2000](READING.md#jpeg2000) segments at once
within one thread budget. Reading and rewriting unchanged compressed
samples require no encoder.

`File.read` loads headers, TREs, text and DESs by default, skipping image
payloads. Use `readAll=true` or `readSegment=[1 2]` to retain selected pixels.
Later, `file = file.readSegment(1)` or `file = file.readAll()` retains pixels
in a new file value. `image = image.read()` loads one image. Accessing `.data`
loads a temporary copy; `pixelsLoaded` reports whether pixels are retained.
See the [deferred reading guide](READING.md#read-pixels-when-needed) for source
lifetime, resource budgets, writing and the MATLAB-only lazy getter.
Ordinary [writes](READING.md#write-deferred-imagery) validate one deferred
image at a time. For metadata edits, `file.write(out, PassThrough=true)`
checks storage structure and copies unchanged deferred payloads without
decoding or verifying pixel values. Full checks remain the default.

Use [`readRegion`](READING.md#read-a-region-or-overview) to extract a chip
without retaining a full image. For example, these calls read a 1,000 by
1,000 chip and a JPEG2000 overview from a large compressed image.

```matlab
chip = file.images(1).readRegion(Rows=[2001 3000], Columns=[8001 9000]);
overview = file.images(1).readRegion(Reduction=3);
```

`nfx.MIECollection.read(manifest)` restores a complete collection. Pass an
explicit cell or string vector of paths for a manifest-free collection.
Use [`readAll=false`](READING.md#process-one-block-or-frame-at-a-time) to
bind all member metadata while deferring imagery. Use `c = c.readBlock(k)`
to retain one block, or `c.blocks(k).image.readRegion(Frame=j)` to read
one frame temporarily.
`File.read` can inspect each member individually; `context_complete=false`
marks collection metadata that still needs binding before effective metadata,
full validation, or writing. Complete collection reads resolve those links.

See the [reader guide](READING.md) for resource limits, diagnostics,
preservation rules, and examples. Run `readingExample(folder)` from the
examples path for a synthetic read/edit/write demonstration. It uses
`file.replaceImage(index, image)` to retain the other segments and metadata.

## API behavior

- Header and TRE metadata use specification mnemonics in lowercase. Numeric metadata requires `double`; pixels retain their native class. Required caller metadata starts unset. RPC coefficient groups contain exactly 20 doubles each, in specification order.
- TREs are editable before attachment. `image + rpc` captures its validated bytes; later edits to `rpc` do not change the image. `file + image` also captures a value snapshot.
- Remove an attachment with `image = image.removeTRE(image.tre_ids(1))`. Files and text segments provide the same TRE API. Remaining IDs and insertion order survive removal; removed IDs are not reused. `tre_records` exposes physical snapshots for inspection. Repeated RPC attachments can be edited, but must be reduced to at most one per image before writing. Attachment checks each concrete TRE's legal owner.
- Set pixels through `image.data`, and block dimensions through `image.header.nppbh` / `nppbv`. Dimensions, bands, block counts, storage width, segment lengths, and file complexity update automatically.
- For uncompressed images, `nbpp` is 8 or 16 according to native storage. Automatic `abpp` uses the largest right-justified sample across all bands and frames. Ordinary all-zero imagery uses one bit. Quality masks and cloud grids also satisfy their [required precision](TRE_SUPPORT.md#quality-and-cloud-images). Set `image.header.abpp` to declare a larger acquisition precision, or `NaN` to restore automatic behavior. A smaller precision must still fit every sample. With `pjust='L'`, automatic ABPP uses the full storage width. An explicit precision requires zero low-order padding bits. Samples are never shifted or converted. Statistics refresh on pixel replacement and indexed edits using bounded temporary storage. Header access does not rescan pixels.
- Imported [C8](READING.md#jpeg2000) images retain their original unsigned 8–16 bit precision in both `abpp` and `nbpp`. The decoder returns `uint8` at 8 bits and `uint16` above 8 bits.
- Append images, texts, DESs, and file-level TREs with `+`. Segment types serialize in NITF order: images, texts, then DESs. Automatic image display levels avoid explicitly assigned levels. Set `idlvl`, `ialvl`, and `iloc` for supplied display relationships; references, unique levels, and nonnegative absolute positions are validated. Supplied corners use `icords='D'` or `'G'` and a 60-character `igeolo`; `icom` accepts up to nine ASCII comment rows or strings.
- `validate()` returns `valid`, `complete`, `scope`, and `issues`. Unknown TREs produce warnings and `complete=false`; affected model relationships remain unverified. SECURA also reports incomplete security-document validation. Each issue includes severity, an identifier, field location, message, and specification reference. `rpc.ascii()`, `rpc.payload()`, and `rpc.bytes()` expose the ASCII payload, payload bytes, and framed TRE bytes respectively.
- `write()` validates first and prepares a temporary file beside the destination. Replacing an existing file requires `Overwrite=true`. Failed preparation leaves the destination intact and cleans up temporary output. Concurrent writers to the same destination require caller coordination.

## Inspecting attached TREs

Find a tag and its direct owners in the [MATLAB TRE catalog](TRE_SUPPORT.md#catalog).
Each concrete class has a `deserialize(payload)` method. To inspect an attached
record, call the method named for its tag on the owner.

```matlab
rpc = image.RPC00B;
[rpc, found, status] = image.RPC00B(ID=image.tre_ids(1));

for index = 1:image.treCount('FREESA')
    freeSpace = image.FREESA(index);
    disp(freeSpace.count);
end

disp(image.tre(1));
```

`image.RPC00B(2)` selects the second **RPC00B logical attachment**, in surviving
insertion order. `ID=` selects an attachment identity, which survives removal
of earlier entries. `treCount()` counts all directly attached types.
`image.tre(index)` selects across all types and returns one scalar
`nfx.TRERecord`. Its `disp` decodes a temporary value, shows bounded field
contents, and summarizes large arrays and nested objects. `tre_records`
continues to return the original homogeneous structs and payload bytes.

Typed retrieval and deserialization return `[object, ok, status]`. A missing,
invalid, or unsupported result returns a **fresh default scalar of the concrete
class** and `ok=false`. Check `ok` before using required metadata. Expected
lookup and parsing failures use status checks without `try/catch`. Status has
`code`, `message`, and `offset` fields; offsets identify the parser position
where available. `NotFound` and `InvalidSelector` distinguish lookup failures.

Decoded objects are independent editable values at their **encoded precision**.
Editing one leaves the stored snapshot unchanged. To replace a user-supplied
attachment, remove its ID and add the edited copy. It receives a new ID at
the end of the list. Most decoders check that re-encoding reproduces the
input bytes. Some also accept [documented import variants](READING.md#supported-content),
including BNDPLC coordinate spellings and early SENSRB continuation breaks.
An untouched attachment retains the original bytes even when a decoded
copy would serialize differently.

Files, text segments, and wrappers provide the same access pattern for their
supported TRE types. Wrapper access inspects direct children; frame/context
resolution remains a separate API. Use `getCONTXA`, `getFSYNWA`, and
`getFASYWA` on decoded wrappers to avoid MATLAB's reserved constructor names.
Child IDs are local to the reconstructed wrapper; IDs are not encoded in NITF.

SENSRB continuation instances sharing one attachment ID count as one logical
record. `image.SENSRB` reconstructs all samples in order. For physical records
outside an owner, use `nfx.SENSRB.deserializeRecords(records)`. Matching
`time_stamp_type` chunks become one `time_stamped_data` group per type, in
first-seen type order. Sample order and duplicate timestamps are preserved;
module-12 uncertainty indices refer to the consolidated groups. Independent
SENSRB attachments remain separate. An unchanged decoded object reproduces
its original numeric spellings and physical payloads, including a producer's
early continuation boundaries. Changing group types or sample counts causes
fresh packing. Raw `tre_records` stay unchanged.
Encoded sentinel categories use
`NaN` for unknown values, `10` for BANDSB NIIRS greater than 9.9, and `1e-100`
for a SENSRB positive standard deviation encoded as underflow zero.

A C8 image exposes its original NPJE or EPJE layer information through
`image.J2KLRA`. The reserved attachment ID is zero. The stored record is
derived from compression. See [placement rules](TRE_SUPPORT.md#placement-and-special-handling)
for other exceptions and [ENGRDA](TRE_SUPPORT.md#engineering-data) for
typed engineering matrices.

Unknown tags read from a file retain their exact opaque payloads, including
inside supported wrappers and overflow. `image.tre(index)` displays their
tag and size without requiring a decoder. `status.metadata_complete` and
`validate().complete` identify incomplete semantic validation. Ordinary
writing preserves these records; requested SNIP enforcement rejects them.
See [unknown TRE inspection and removal](READING.md#unknown-tres).

Run [`inspectionExample()`](examples/inspectionExample.m) with `src` and
`examples` on the MATLAB path. The core storage stays homogeneous, typed
methods have concrete return classes and the display dispatcher returns
no heterogeneous object. See [Coder limits](#tests-and-limits).

## Text and support data

```matlab
text = nfx.TextSegment(sprintf('First line\nSecond line'), ...
    header=nfx.TextHeader(textid='TEXT001', txtdt='20260915120000', ...
        txtitl='Synthetic text', tsclas='U'));
file = file + text;
```

`TextSegment` accepts BCS standard text (`STA`): printable ASCII, line endings, and form feed. It normalizes line endings to CR/LF and derives the encoded byte count. Text-only files are supported. `txtalvl=0` associates text with the file; a nonzero value must identify an image's display level.

`DESSegment(DATA,header=nfx.DESHeader(...))` accepts supplied `uint8` payload bytes, with `desid`, `desver`, `desclas`, and optional `desshf` header bytes. Generic validation checks the container and byte limits; it does not establish the semantic validity of an arbitrary registered DES payload.

TRE attachment preserves complete records and order. NFX uses an inline capacity of 99,985 **framed bytes** for file and image extended areas, a conservative policy within the field limits. Text extended areas allow 9,713 framed bytes so the subheader fits its 9,998-byte limit. The remaining suffix moves intact into one overflow DES per owner. Concrete TRE payloads use their schema limits, generally at most 99,985 bytes; imported opaque payloads support the full 99,999-byte length field. The 11-byte envelope is additional. For new files, `file.des` lists supplied DESs followed by derived overflow records. Imports retain interleaved overflow positions and their markings. Image and text overflow markings travel with the segment when it is copied or replaced. Callers cannot attach `TRE_OVERFLOW` directly.

For file/image owners containing GLAS/GFM TREs, packing uses the extended area first, then the user-defined area, then a whole-record overflow suffix, as required by Appendix M. Logical insertion order spans those areas even though the user-defined area occurs first in the physical header. A record too large for either inline area remains intact in overflow. Removing all GLAS/GFM TREs restores the ordinary extended-area policy.

Imported files retain their original metadata-area partition until
attachments or compression change. This also preserves user-area records
when their tags have no known concrete schema.

## Spectral and motion metadata

| Records | Supplied metadata |
| --- | --- |
| `CSDIDA`, `ACFTB`, `AIMIDB` | Dataset, aircraft, and acquisition identifiers |
| `BANDSB`, `ILLUMB` | Spectral characterization and illumination |
| `HISTOA` with `HistoryEvent` | Chronological image processing history |
| `CSCRNA`, `FCRNSA`, `ICHIPB`, `MATESA` | Corners, chip mapping, and related products |
| `MIMCSA`, `CAMSDA`, `MICIDA`, `TMINTA`, `MTIMFA`, `MTIMSA` | Motion collection descriptions, camera sets/core identifiers, intervals, temporal blocks, and frame timing |
| `FSYNWA`, `FASYWA`, `CONTXA` | Frame, asynchronous time, and collection-context metadata wrappers |

These definitions encode caller-supplied metadata. They do not calculate radiometry, illumination, aircraft state, sensor identity, or processing history. The pinned definitions use the supplied STDI-0002 appendices through 2025. Additional registry values absent from those publications are not assumed valid.

`BANDSB` takes one `nfx.SpectralBand` per stored band. It derives counts and
masks and requires matching optional groups across bands. If you supply
`cwave` or `nom_wave`, set the corresponding `ImageHeader.isubcat` in
nanometers. NFX compares the encoded values at the six-byte header precision,
including conversion from wavenumbers. These checks apply even with SNIP
disabled. When an adjustment surface is present, supply a finite altitude
for `WITHIN ATMOSPHERE` and leave it at `NaN` for every other surface.
Imported records retain their original IEEE NaN bytes.

`ILLUMB` uses band-by-set matrices, other-source-by-band-by-set arrays, and
explicit `P`/`M` methods. Supply its vertical reference when any target height
is known. Leave both vertical reference fields blank when all heights are unknown.

`MTIMSA` keeps `dt` and `dt_multiplier` as native `uint64`, including values above `flintmax`. Its derived `dt_size` supports one through eight bytes; an explicit width must fit every delta. Timestamps preserve their supplied decimal text and permitted unknown digits.

Wrappers support ordered `+` snapshots and `removeTRE`. NFX validates
nesting, effective file or image scope and payload size. Use
`file.effectiveTREs(imageIndex, frameIndex)` for the records that apply
to a frame. See [wrapper placement](TRE_SUPPORT.md#placement-and-special-handling)
and [motion collection validation](#motion-collections-and-manifests).

`MICIDA` associates each supplied camera UUID with a MISB ST 1204.3 textual core identifier. It validates structure version 01, sensor/platform/window or minor-ID usage, UUID versions 1/4/5 and variant, and the two hexadecimal check digits. Counts and text lengths derive automatically. Each instance supports 1–999 cameras within 99,985 payload bytes; attach further instances as needed. Supplied letter case is preserved, while camera/core uniqueness checks ignore it.

```matlab
cameraID = '865efd9c-ef8a-41c3-8244-b885afcc40bf';
platformID = 'ed8a9ab8-72e2-4165-9979-7e5af54a5b9a';
coreID = nfx.MICIDA.coreIdentifier(120, {cameraID, platformID});
identifiers = nfx.MICIDA(cameras=nfx.MICIDA.camera(cameraID, coreID));
file = file + identifiers;
```

This example uses the published ST 1204.3 example IDs. Usage 120 (`0x78`) declares physical sensor and platform identifiers. The formatter takes canonical 8-4-4-4-12 UUIDs and emits MIIS's eight groups of four digits with its check value. It does not create identifiers or verify the source device, UUID generation method, or global uniqueness. Camera UUIDs need not equal a core identifier's sensor UUID. MIECollection checks collection-wide camera/core uniqueness and complete camera coverage.

## Sensor metadata and time series

`nfx.SENSRB` implements the 15 modules of Appendix Z 2.3. Supply general collection fields and the required reference/position fields, then add optional module fields and repeating groups:

```matlab
sensor = nfx.SENSRB(sensor='TEST SENSOR', platform='TEST PLATFORM', ...
    operation_domain='Airborne', ...
    start_date='20260915', end_date='20260915', ...
    start_time=43200, end_time=43201, reference_time=0, ...
    latitude_or_x=40, longitude_or_y=-105, altitude_or_z=1000);
sensor.time_stamped_data = nfx.SENSRB.timeSeries( ...
    '06a', [0 1], [40 40.001]);
sensor.uncertainty_data = nfx.SENSRB.uncertainty('06a', 0.5);
image = image + sensor;
```

This example supplies synthetic measurements. Registered sensor/platform/detection labels and the scientific truth of metadata remain the provider's responsibility. `content_level` is an explicit declaration checked against its module prerequisites; NFX does not infer achievable geolocation accuracy. Levels 6–9 require optical geometry defining both detector dimensions. Redundant detector metrics, FOVs, and focal length must agree within their encoded quantization plus 0.01 percent relative tolerance. Coordinate and parameter units follow Appendix Z, including centimeters/inches for detector metrics and focal length, degrees for geographic coordinates, and meters/feet for their uncertainties.

`pointSet`, `pixelSeries`, and `additionalParameter` construct the other repeating groups. Numeric metadata uses double; text samples use character rows or strings. `transform_param` contains a supported 0-, 2-, 4-, 5-, 6-, or 8-coefficient transform. Module flags, counts, lengths, and continuation boundaries derive from the supplied data. Optional numeric `[]` means omitted; `NaN` means unknown only where the field permits it.

Module 12 splits automatically at the physical payload and loop-count limits. `sensor.physicalRecords()` returns ordered `tag`/`payload` structs. Each subsequent instance contains the minimum reference/position metadata and remaining time series. All non-module-12 data stays in the first instance and must fit there. Sample order, duplicate-time precedence, and the original `start_time` reference are preserved. `+` captures all instances under one attachment ID; `removeTRE` removes that whole group. `payload`, `bytes`, and `cel` reject a logical SENSRB that needs several instances.

Uncertainty indices are checked against known numeric fields and loop samples. An uncertainty targeting a time-series sample moved to a later instance is explicitly rejected: the standard's first-instance uncertainty placement does not provide an unambiguous cross-instance sample index. Direct parameter uncertainties remain supported with large series. Wrappers retain their own payload limit; automatic SENSRB splitting does not make a single oversized wrapper valid.

Splitting also rejects a continuation that would re-emit a required reference position conflicting with an earlier sample at that same reference, when the continuation no longer indexes that position parameter as dynamic. This safeguards later-record precedence without inventing a new position or time. Both time-only and explicit pixel references are checked; an explicit pixel reference has the standard's priority.

NFX checks the orientation basis and quaternion before and after rounding
to the ten-byte fields. Appendix Z, section Z.4.3.2 permits at most two
exponent digits. In exponential fields, a nonzero calibration coefficient,
transform coefficient or correlation below `1e-99` in magnitude fails
validation. For a positive standard deviation, NFX follows section Z.5.14.1.
It encodes values below `1e-99` as zero and caps values at `9.99999e99`.

### Known SENSRB velocity deviation

For compatibility with an existing sensor's products, NFX permits
`method='Pushbroom'` or `'Whiskbroom'` with `content_level=8` and omitted
velocity module 10. Leave `velocity_north_or_x`, `velocity_east_or_y`, and
`velocity_down_or_z` all empty (`[]`). NFX reads and writes these records with
the module's presence flag set to `N`, preserving the declared content level.
It does not synthesize velocity values. A partially populated velocity module
still fails validation. Synchronization (module 12 or 13), calibration,
uncertainty, and the other level-8 requirements remain enforced. Other
content levels and the multi-frame methods retain their existing checks.

This is a **known deviation from strict specification requirements**:
STDI-0002 Volume 1, Appendix Z, **SENSRB 2.3, technical update 19 June 2025**,
section **Z.5.1.2**, **Table Z.5.1-1, footnote a, page Z-54**, requires modules
10 and either 12 or 13 at content levels 4 and higher for multiple-frame,
pushbroom, and whiskbroom methods. Section **Z.5.10, page Z-96**, further
explains that module 10 must supply velocity when photogrammetric functions
need it to justify content level 4 or higher. Acceptance of this exception
does not establish strict conformance to those requirements.

## Replacement sensor models

Run [`rsmExample()`](examples/rsmExample.m) with `src` and `examples` on the
path for a synthetic adjusted model. Use `file = rsmExample()` and then
`file.write(...)` with a destination path. For RSMAPA, RSMDCA and RSMECA,
see the [limits on cross-record checks](TRE_SUPPORT.md#relationships-that-need-external-checks).

NFX writes supplied RSM Set AB models using `RSMIDA`, `RSMPCA`, `RSMPIA`, `RSMGGA`, `RSMGIA`, `RSMAPB`, `RSMECB`, and `RSMDCB`. These records attach to an image with the same snapshot/removal behavior as other TREs. A writable set requires one identification record, polynomial sections or grid sections (or both), consistent original-image identifiers and editions, and complete section coverage. Section directories are required for multiple sections. Their sizes divide the inclusive RSM image domain; sections may have fractional sizes. Separate editions of one original image may occupy different segments. Segments sharing both a known original-image ID and edition must carry identical sets; different known original images require different editions.

- `RSMPCA` coefficient arrays are **X-by-Y-by-Z**, at most 6 elements along each axis. Powers and counts derive from the array shape; coefficients serialize with X changing fastest. A 2-by-1 coefficient array defines a linear X term; a 1-by-2 array defines a linear Y term. Normalization scales may be signed but must be nonzero.
- `RSMGGA.plane(rcoord,ccoord,ixo=...,iyo=...)` accepts **X-by-Y** matrices of nonnegative pixel offsets from `refrow` and `refcol`. Grid points serialize with Y changing fastest. Use NaN for unavailable coordinates. `fnumrd` and `fnumcd` choose 1–3 fractional digits; digit widths derive after rounding. Plane offsets reference the first plane, whose offsets are zero. Grid sections remain indivisible and must fit 99,985 bytes.
- `RSMParameters` defines the ordered image-space power triples or ground-space identifiers used by adjustment and covariance records. It validates normalization, Local coordinate frames, and optional orthonormal basis mappings. `RSMAPB.parval` follows the active parameter order. Its published payload limit of 28,411 bytes also applies when individual parameter-count limits would permit a larger combination.
- `RSMDCB.block(iidi,crscov)` supplies a full direct covariance block. Row counts refer to the associated image; column counts refer to `iidi` and may differ. Multiple instances in one set must collectively include one auto-covariance block and parameter definitions, without duplicate image pairs. Applicable adjustment definitions must agree, and all adjustment/covariance records in an edition share the most recent process ID. Covariance references resolve by image ID and process ID. Supplied blocks from alternate editions sharing that pair are combined for validation; conflicting definitions or conflicting copies of a block fail. Available matching versions are checked jointly; unavailable versions are preserved without claiming their covariance has been checked.
- `RSMECB.subgroup(errcvg,tcdf,correlation)` supplies an independent original-parameter subgroup. Original covariances are positive definite; direct and unmodeled covariances may be positive semidefinite. `RSMCorrelation` accepts convex piecewise-linear breakpoints or the four CSM parameters. Covariance, basis, and correlation checks also examine the encoded numeric values. No model fitting, geolocation, uncertainty propagation, or scientific accuracy claim is made.

Without an `ICHIPB` mapping, stored pixels are treated as the original full image; known original dimensions must agree. With a mapping, known full-image dimensions must agree across the companion records, and mapping quadrilaterals must be nondegenerate. Output corners follow their declared upper/lower and left/right ordering and fit the stored raster's CCS position. File validation resolves attached-image positions through their parent chain. The RSM validity domain may be a subset of the original image. Wrapped RSM records are validated in each effective frame context before writing. Generic structural RSM validity does not establish SNIP mensuration conformance.

## GLAS/GFM metadata

Run `addpath('src','examples'); file = glasExample();` for a complete synthetic scanner example. `CSEXRB`, `CSRLSB`, and `CSWRPB` attach as TRE snapshots. The typed `CSATTB`, `CSEPHB`, `CSSFAB`, and `CSCSDB` descriptors attach directly with `file = file + descriptor`; `descriptor.segment()` also returns a verified `DESSegment` snapshot. Editing that snapshot's raw bytes or header invalidates its typed proof. Edit the descriptor and capture it again instead.

The implementation follows the current May 2025 Volume 2 Appendix M definitions. It supports supplied scanner and framing metadata, partial Level 0 metadata, shared supporting DESs, spatial segmentation and `ICHIPB` mappings. It checks actual forward UUID references, current display levels, sensor types, band identities, frame counts and applicable warping/rolling-shutter relationships. Optional reverse element UUIDs can remain external or refer to removed images after chipping. Complete image-plane UUIDs and DES UUIDs are caller-supplied; no identifiers, sensor science or coordinate conversions are invented.

- `CSATTB` and `CSEPHB` support definition versions 1/2 and ECF/ECI. Version-two ECI includes an `EarthOrientation` value. Attitude uses normalized JPL quaternions with **Q4 scalar**; ephemeris uses supplied XYZ rows and optional velocity/acceleration. Dates and reference times retain exact text. Sample intervals are double seconds. Julian transformation epochs retain eleven fractional digits as text.
- `CSSFAB` writes version two. Scanner field-alignment pairs, framer corner grids, fiducial transforms, interior orientation and optional telescope optics use their named value descriptors. Counts derive from homogeneous arrays. `SensorBand.isubcat` is in micrometers; `ImageHeader.isubcat` is a double row in **nanometers**, with NaN for blank. `ImageHeader.irepband` accepts a cell row of supported display labels or empty for defaults. Supplied band indices are primary; uniquely matching supplemental identities also support reordered bands. Unresolvable or ambiguous mappings fail validation. Arbitrary text subcategories and LUT bands are outside the supported subset.
- `CSCSDB` writes version one. `SensorErrorCore` / `SensorErrorGroup` describe fundamental errors and correction posts; `CalibrationErrorGroup`, `TimeSyncError`, and `UnmodeledErrorGrid` describe the other allocations. `SPDCF` combines weighted `GLASCorrelation` components. References resolve within their containing DES. Covariance matrices must remain positive semidefinite after encoding; correlation weights must still sum to one at their encoded precision. Optional `adj` / `errcov_c4` cover all supplied adjustable parameters and preserve the original error model.
- `CSEXRB.exploitation` accepts `ExploitationInfo` with collection criteria, imaging operations and quality metrics. Supplied target ID and time must match image-header `tgtid` and `idatim`. `CSRLSB` stores a row-by-column grid of four corner time offsets. `CSWRPB` stores supplied warping polynomials; framing warps require CSSFAB calibration with a 1-by-1 fiducial array. NFX does not warp pixels.

CSCSDB's optional `spdcf_id_adj` uses the defined reserved area in current Table M.6-5. Its field-count markers conflict with the table's stated minimum lengths, and older packing criteria still say its reserved length must be zero. NFX follows the explicitly counted fields for generic encoding and does not claim profile conformance for that optional combination pending clarification.

These checks establish supported encoding and associations, not scientific sensor-model accuracy, covariance propagation, CSM execution or Level 2 conformance. Incomplete generic metadata is permitted. Wrapped models resolve against their effective image/frame contexts, including shared DESs for different groups of motion frames.

## Selected SNIP profile

`File.validate(SNIP_COMPLIANT=true)` checks supplied metadata against the **SNIP 1.2 CN1 airborne nonrectified MSI** case. Generic NITF validation remains the default. Profile failures carry stable issue identifiers, field locations and specification references. Writing with the same option performs these checks before touching the destination and requires the filename prefix to equal FTITLE, with a `.ntf` extension.

```matlab
addpath('src', 'examples');
file = snipExample();               % Synthetic two-band RSM example
report = file.validate(SNIP_COMPLIANT=true);
assert(report.valid);
file.write([file.header.ftitle '.ntf'], SNIP_COMPLIANT=true);
```

The supported case uses unclassified, unsigned 8/16-bit still images with supplied D/G geographic corners. Spectral images require CSDIDA at file level and BANDSB, CSCRNA, HISTOA, ILLUMB, ACFTB and AIMIDB at image level. Checks cover placement/counts, known spatial response, band IDs and wavelength order, nanometer ISUBCAT values, acquisition/processing times, registered processing comments, illumination datums and supplied sensor angles. Symmetric bands use CWAVE/FWHM; asymmetric bands use NOM_WAVE/LBOUND/UBOUND. Each image uses one complete BANDSB instance.

Multiple complete images may use sorted `MSI:000001` identifiers or uppercase base-26 suffixes; segmented-image identifier forms remain outside this case. Later HISTOA events inherit unchanged processing comments. Additional standard citations support numbered author and custodian blocks; the SNIP citation itself must omit authors and include its certification status.

- At least one complete mensuration metadata path is required: RSM with the appropriate nonadjusted/adjusted covariance companions, or ECF GLAS/GFM with associated attitude, ephemeris, field alignment and covariance DESs. GLAS attitude/ephemeris samples must cover the supplied acquisition event. Supplemental generic metadata may accompany a complete path. RPC00B alone cannot satisfy this check.
- Supplied mono/RGB quick looks precede spectral images, use one unpadded block, preserve source identity/corners/aspect ratio, and describe their displayed source bands and wavelengths in ICOM1. NFX does not generate quick-look pixels.
- Integer spatial crops require ICHIPB original-image mapping, a HISTOA crop event and file-level MATESA parent lineage. Resampled/spectral chips, rectified imagery, HSI, geolocation grids, cloud masks and pixel-metric products are outside this selected case.
- `nfx.snipCitation(file.header,1)` supplies the required SNIPSTD text segment with the pinned standard identity and `PRODUCT_CERT_DATE: ----------`. This explicitly records unknown certification. Additional ordered citations are supported.

The pinned CSDIDA catalog identifies airborne/WAMI with platform code **9I**; the selected validator accepts that code. **AU is the Aurora satellite**, not a generic airborne code. Additional airborne registrations need an authoritative catalog update before they can be accepted. The SENSRB-only SNIP mensuration path fails with `SNIPSENSRBProfileUnavailable`: the separate NGA SENSRB image-to-ground profile is not present in the supplied library. SENSRB serialization, continuation splitting and supplemental use are implemented. The conflicting optional CSCSDB adjustment-correlation area likewise cannot establish the sole GLAS SNIP path.

A passing report establishes the implemented structural and supplied-metadata checks. It does not establish the truth of sensor calibration, model accuracy, illumination target being the actual image center, correct parent-data inheritance, or external product certification. Those require provider evidence and scientific evaluation. See the [requirements-to-test mapping and reference decisions](tests/README.md#profile-requirements-and-test-mapping).

## Motion collections and manifests

Run `addpath('src','examples'); collection = mieExample();` for a self-contained synthetic collection with two layers, three cameras, two camera sets, two intervals, and a supplied quick look.

```matlab
files = collection.plan();      % Manifest first, then interval/set order
assert(collection.validate().valid);
paths = collection.write(pwd);  % Publishes imagery first, manifest last
```

`MIECollection` supports original-resolution NC temporal blocks and single-frame C8 snapshots. Supply arrays of `MIMCSA` layer summaries, `CAMSDA` camera sets, `MICIDA` core identities, and `TMINTA` interval definitions. Append `MotionBlock` values containing an image, editable `MTIMSA` timing, and exact start/end timestamps. Counts vary at runtime. Supply camera UUID and interval index in each block; image index, camera-set/layer references, temporal-block index, and frame count derive from the collection. Do not also attach MTIMSA to the block image.

- Pixels are rows-by-columns-by-bands-by-frames, with a constant native class and shape within each segment. A single frame uses IMODE B; multiple monochrome frames use F and multiple multiband frames use T. Bytes run through spatial blocks, frames, bands, rows, then columns. Edge padding, ABPP, LI, and motion complexity levels 51/54/57 derive automatically.
- Camera dimensions and CCS placement, layer rate bounds, consecutive chronological intervals, nonoverlapping camera blocks, and exact frame timestamps are checked before output. One constant `dt` applies to **every** frame, including the first offset from `base_timestamp`. Integer arithmetic preserves products beyond uint64 without double rounding. Unknown fractional timestamp digits retain their precision; comparisons use the precision common to both operands. Motion block ends are exclusive; a supplied still may have equal start/end times.
- One imagery file is generated per available camera-set/interval group, with canonical `.cNiN.ntf` or single-set `.iN.ntf` names. Each contains the full common collection definitions, its MTIMFA mappings, and derived per-image MTIMSA. A mapping must fit its specified single-record limit; NFX does not split MTIMFA in ways the standard does not permit.
- The manifest is enabled by default. Its FILE001, FILE002, etc. text segments contain the complete CR/LF-separated filename list, split only between entries. `manifest_mtimfa=true` includes the complete mapping set. `available=false` blocks preserve supplied missing-imagery times; groups with no available imagery require these mappings in the manifest.
- `quicklooks` accepts supplied single-frame images with selection comments and MTIMSA scope/time metadata. Associations must identify existing collection entities. NFX writes these images into the manifest without generating or resampling their pixels.
- `file_templates` supplies optional headers, TREs, text and DESs for a particular set/interval; `manifest_template` supplies manifest metadata. The planner owns imagery and collection-definition TREs. Edit the collection and replan to update these snapshots.

`FSYNWA`, `FASYWA`, and `CONTXA` select effective metadata before model validation. Physical byte offsets determine within-file override precedence, including user-defined areas and TRE-overflow DESs. FASYWA uses exact frame times and exclusive end limits; synchronous metadata takes precedence over overlapping asynchronous metadata. RSM sections retain their section identities, and augment/partial-override records such as SENSRB retain their ordered parts. MTIMSA itself stays unwrapped as the primary temporal-block timing record.

CONTXA resolves image/frame indices and collection camera-set, camera, interval and temporal-block hierarchies. Metadata in a manifest or another imagery file can describe a target image. Planned File values capture the relevant collection catalog and foreign snapshots; editing such a bound File requires replanning from the collection. Conflicting cross-file overrides fail explicitly because independent files have no common byte-offset order. Identical repeats are coalesced for validation; original output bytes remain intact.

`[records,fileRecords] = file.effectiveTREs(imageIndex,frameIndex)` exposes effective image and file-header snapshots. `byte_offset` is zero based; `file_index=0` identifies the current file, and positive indices identify source files in the captured collection plan. These diagnostic offsets are separate from logical `tre_ids` used for removal.

Collection writing validates every planned file and every destination before publishing. Each file keeps the ordinary temporary-write/replace protection. A later filesystem failure reports the failed path and all paths already published, and leaves the old manifest untouched until the final publication step. This is **not a collection-wide transaction**. Retry/recovery and concurrent writers require caller coordination. `Overwrite=true` explicitly allows per-file replacement.

### Compressed motion frames

Prepare each single-frame image with `image.compress(encoder, Profile='NPJE')`
or `Profile='EPJE'`, then supply it to a `MotionBlock`. Both profiles support
native `uint8`/`uint16` MONO, RGB and MULTI arrays within the
[codec's documented bounds](prototypes/openjpeg/README.md). See
[`compressedCollectionExample`](examples/compressedCollectionExample.m) for
a complete synthetic two-frame collection.

For this C8 configuration, the layer's `MIMCSA` decoder fields are:

```matlab
layer.mi_req_decoder = 'C8';
layer.mi_req_profile = 'ISO/IEC 15444-1';
layer.mi_req_level = 'class2';
```

NPJE and EPJE are encoder selections; `MI_REQ_PROFILE` uses the formal JPEG
2000 profile name above (STDI-0002 Appendix AF, AF5.1). Every segment in a
layer must agree with that layer's decoder. Different layers may use NC and
C8 in the same collection. `IC`, `COMRAT`, `J2KLRA`, lengths and complexity
derive from the captured encoding. Validation and writing never invoke the
codec or alter pixels.

A motion frame retains its actual nonzero nominal rate and `.M` category.
An empty `MTIMSA.dt` places a single frame at its supplied base timestamp;
a supplied delta remains an offset. One frame per segment uses legacy NITF
complexity levels 3/5/6/7/9, derived from actual dimensions, representations,
counts and lengths. Frame count across the collection alone does not select
51/54/57. These rules follow MIE4NITF 1.3.3 sections 6.9.4.4 and 9.2 and
Appendix AF's MTIMSA definition.

NFX preserves supplied camera placement, acquisition times, geometry and
sensor-model metadata, including RSM sections and ordinary TRE overflow.
It does not choose segmentation, assign application identities, fit models,
resample imagery or invent acquisition timing. Both file and collection
readers preserve supported codestream bytes for rewriting. Masked C8 (M8),
multi-frame compressed segments (CB/MB), IMODE X and reduced-resolution
collections remain outside the implemented collection subset; this is not
a claim of support for every MIE4NITF combination.

Host readers use caller-selected limits and advisory memory warnings above
4 GiB by default. See [memory policy and limits](READING.md#limits-and-diagnostics).

## Tests and limits

```matlab
results = runTests(Coverage=true);
```

This runs only the NFX suite in `tests/nfx/`, including independent byte checks,
MATLAB reader round trips, metadata and layout boundaries, snapshot/removal
behavior, and injected filesystem failures. Reports go under ignored
`coverage/nfx/`; generated files use temporary fixtures.

See [test and compatibility notes](tests/README.md).

| Image storage | Read and preserve unchanged | Encode new samples |
| --- | --- | --- |
| NC, uncompressed | Yes | Yes |
| [C5 or masked M5](READING.md#predictive-lossless-jpeg), predictive lossless JPEG | Yes, for the supported MONO and RGB layouts | No |
| [C8](READING.md#jpeg2000), lossless NPJE or EPJE | Yes, for the documented profiles | Windows OpenJPEG executable or optional OpenJPEG MEX |

Assigning replacement pixels to a compressed image selects NC. To create
a new C8 snapshot, compress the replacement image explicitly.
Classified products, LUTs, other compression formats and image-header
coordinate representations beyond D/G are outside scope. SNIP validation
covers the selected case above. MIE validation covers the documented
original-resolution NC and single-frame C8 subset. NFX does not fit or
evaluate RPC models.

MATLAB Coder remains a design priority. Implementation uses qualified names,
applicable `%#codegen` annotations and native pixel storage. Compiled
compatibility and R2023b execution remain **unverified**. Temporary-file
creation and publication need a tested generated-code path. The host helper
`publishCollection` isolates the exception handling used to report partial
publication.

The [portable Coder kit](CODER_TESTS.md) exports source for a separate licensed
machine and archives concrete compilation/execution results. Run
`archive = exportCoderTests`, extract that ZIP on the other machine, and run
`report = runCoderTests`. Return `report.archive` for compatibility analysis.
`ReferenceOnly=true` checks the MATLAB reference paths without compiling;
missing prerequisites are recorded separately from passes.
