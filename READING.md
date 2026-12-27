# Reading NFX files

NFX reads the NITF 2.1 layouts its writer supports and can import predictive
lossless JPEG for unchanged-stream rewriting. It returns the same
value classes used to construct files, with editable metadata and deferred
native `uint8` or `uint16` pixels. This is a bounded reader, not a promise to
accept every valid NITF file from another producer.

## A single file

```matlab
[file, ok, status] = nfx.File.read('source.ntf');
if ~ok
    fprintf('%s: %s\n', status.code, status.message);
    return
end

comments = file.images(1).header.icom;
[rpc, found] = file.images(1).RPC00B;
if found
    disp(rpc.line_num_coeff);
end

for index = 1:file.images(1).treCount('FREESA')
    record = file.images(1).FREESA(index);
    fprintf('Free-space payload: %d bytes\n', record.count);
end
```

Configure MATLAB's path through **Home > Set Path > Add Folder** and select
only the NFX `src` folder. Namespace subfolders resolve through that parent.
Recursively adding the repository root can expose old validation checkouts
under the ignored `artifacts/` folder.

### Read a region or overview

Start with the default metadata read. For a large JPEG2000 image, the
following returns a 1,000 by 1,000 chip and then an overview of the whole
image at one eighth of the original resolution along each axis.

```matlab
[file, ok, status] = nfx.File.read('source.ntf');
assert(ok, status.message);
image = file.images(1);

[chip, ok, status] = image.readRegion( ...
    Rows=[2001 3000], Columns=[8001 9000]);
assert(ok, status.message);

[overview, ok, status] = image.readRegion(Reduction=3);
assert(ok, status.message);
assert(~image.pixelsLoaded);
```

`Rows` and `Columns` each take an inclusive, one-based `[first last]`
range in **full-resolution source coordinates**. Omit either range to
include that entire dimension. The result contains every band and defaults
to all frames in the native sample class. `Frame=k` selects one one-based
frame. The default `Reduction=0` gives exactly the same values as indexing
the full pixel array.

NPJE and EPJE also support `Reduction` from 1 through 5. NFX decodes a
JPEG2000 wavelet resolution level. Combine ranges with a reduction to
return the corresponding rectangle of the overview. Map **each** range
endpoint to `ceil(endpoint / 2^Reduction)`. For instance, source rows
8 through 17 at level 3 cover overview rows 1 through 3. A 5,000 by
15,000 source gives a 625 by 1,875 overview at that level.

The returned array is independent. No pixels or compression snapshots
are added to the original value. A deferred image still requires its
unchanged source file, and `status.pixels_complete` still reports whether
the image retains all pixels. On failure the result is empty and `ok`
is false. For a loaded image, a level-zero request indexes memory directly.
Higher levels use the stored JPEG2000 snapshot. Replacing pixels or
uncompressing removes that snapshot. Positive reductions on NC, C5 and M5
return `UnsupportedFeature`.

| Storage | Work on a deferred region |
| --- | --- |
| NC | Seek to intersecting storage blocks. With `Frame=k`, read only that frame's band planes in each block. |
| C5, M5 with only a pad mask | Scan frame boundaries from the beginning through the last touched block. Only touched blocks undergo pixel decoding. Later rows can take longer. |
| M5 with a block mask | Check the mask directory and the first stored frame's APP6, then fetch intersecting stored blocks by offset. Omitted pixels use the usual fill rules. |
| C8 | Check the main header and tile-part directory. For a crop, fetch all parts of intersecting tiles. A whole-image overview still reads the complete encoded stream. |

A full-resolution region checks the returned source samples, including
binary or percentage CLOUD codes. Reduced wavelet values can be intermediate
intensities even for a binary source. Other samples or unvisited tiles can
still be corrupt. Use `read` for complete image checks.
The MATLAB-only path works for every layout above. Rebuild older reader
or OpenJPEG MEX files to enable their region operations.

This host method accepts the [decoder options](#decoder-selection) and
inherits limits from the deferred image. `MaxPixels` counts **returned**
samples across all bands and selected frames at the requested level. `MaxBytes`
limits image payload bytes read, including needed markers, tables, any
sequential scan and complete selected blocks or tile-parts. Source header
identity checks are separate. An already loaded image needs no payload
I/O. Block, tile and codec workspaces can be larger than the returned
array. [Memory warnings](#limits-and-diagnostics) are advisory.

### Prepare an index for repeated regions

Indexing is optional. It leaves pixels deferred and can read compressed
bytes during preparation. A default file read still skips image payloads.

```matlab
[file, ok, status] = nfx.File.read(path, IndexImages=true);
if ~ok, disp(status), return, end
[chip, ok, status] = file.images(1).readRegion( ...
    Rows=[100 199], Columns=[500 699]);
```

For an existing file, use `[file, ok, status] = file.indexImages([1 3])`
or omit the indices for all deferred images. For just one image, use
`[image, ok, status] = file.images(1).index()`. Keep the returned value.
`image.isIndexed` is true after preparation of a deferred image. Loading
or replacing its pixels clears the index. Loaded images are skipped.
Failed preparation preserves the input value, including earlier indexes.

* NC uses arithmetic addressing. No payload scan is needed.
* C5 and M5 without a block mask require a one-time sequential scan.
  Repeated requests can then seek directly to the selected frames.
* M5 with a block mask retains offsets, pad flags and the fill code.
  Preparation checks the first stored APP6 when present.
* C8 retains main-header information and the tile-part directory.
  Each request reads its selected parts and checks the end marker.

No pixels, file handles or global cache are retained by indexing. The
same source identity checks apply. A directory can be valid while skipped
frames or tiles are corrupt. Use a full read to verify all pixels.
`MaxBytes` bounds payload bytes inspected for a later index request.
On the initial read the limit includes metadata, selected payloads and
preparation of the remaining deferred images. `MaxPixels` still applies
to subsequent decoding. Choose `readSegment` to retain selected pixels.

### Read pixels when needed

The default reads complete supported headers, TREs (including overflow),
text and DES payloads. It seeks past image payloads without reading or
decoding them. Every image remains present in `file.images`, with dimensions,
comments, band metadata, TRE accessors and segment lengths available.

```matlab
% Retain every image's pixels during the initial read.
[file, ok, status] = nfx.File.read('source.ntf', readAll=true);

% Retain pixels only for image segments 1 and 2.
[file, ok, status] = nfx.File.read('source.ntf', readSegment=[1 2]);

% Load additional pixels into a new value; retain the returned object.
[file, ok, status] = file.readSegment(3);
[file, ok, status] = file.readAll();

% Load an independent image value.
[image, ok, status] = file.images(1).read();
file = file.replaceImage(1, image);

% Convenient temporary access, without retaining pixels in file.
pixels = file.images(1).data;
```

`readSegment` uses one-based **image segment** indices, regardless of text or
DES order. Supply a row of distinct double indices. The file keeps its order.
Use either `readAll=true` or `readSegment=...` in the initial call. File-level
methods delegate decoding to `ImageSegment.read`. Already loaded images are
reused, and a failed explicit read leaves the original value unchanged.

`image.pixelsLoaded` reports whether native pixels are retained. A `.data`
getter loads a temporary image when needed; repeated accesses can repeat
I/O and decoding. Use the explicit methods to retain pixels. Getter failures
throw `nfx:ReadPixels`; explicit methods provide `ok` and `status` instead.
Displaying an image, inspecting headers, and validating metadata do not
trigger pixel reads. `compression` remains empty until a compressed image
is loaded. Compression header fields and any C8 J2KLRA are available immediately.
For C8, the metadata read checks COMRAT and J2KLRA against the dimensions,
band count and declared segment data length. A mismatch identifies the image
and its subheader offset. The codestream itself stays deferred.

Unloaded images retain an absolute source path, offsets, source size and
modification time, and header snapshots. Moving/deleting the source or
changing its size, timestamp or headers makes a later read fail. These checks
are not a hash of the skipped payload: changes that preserve all these
attributes cannot be detected in advance. Loaded images no longer depend
on the source. Assigning `image.data` replaces that dependency and restores
ordinary uncompressed storage.

`status.pixels_complete` is false while any image is deferred. Metadata-only
success does not establish pixel precision, padding, cloud-value or compressed
codestream validity. Validation reports `PixelsDeferred` warnings and
`complete=false` until pixels are loaded; `metadata_complete` still describes
the supported metadata. If a later `readAll`, `readSegment` or image `read`
fails, the returned value and its completeness flags describe the original
state. The diagnostic identifies the failed request. Writing leaves the
caller's original value unchanged.

Automatic `.data` loading uses the existing dependent-property getter, with
host I/O excluded by `coder.target('MATLAB')`. Generated code can use already
loaded arrays; it rejects deferred access. No handle cache, `subsref` overload,
or heterogeneous decoded collection is introduced. Compiled compatibility
remains unverified locally because no MATLAB Coder license is available.

Use `numel(file.images)` before selecting an image in a file that might
contain only text or support data. Typed TRE methods return a new concrete
value; editing it does not change the attachment. Raw payloads remain in
`tre_records`. Imported attachment IDs are new local identities, since IDs
are not stored in NITF. Encoded metadata precision is preserved; original
pre-serialization precision cannot be recovered.

For an ordinary file with complete context, editing `file.header` and
calling `file.write('copy.ntf')` preserves the attached segments. To update an
image snapshot, use `file = file.replaceImage(index, image)`; other images,
text, support data and file-level TREs retain their places. Existing
destinations require `Overwrite=true`. Validation runs again before writing.

### Write deferred imagery

```matlab
[file, ok, status] = nfx.File.read('source.ntf');
assert(ok, status.message);
file.header.ftitle = 'Reviewed collection';
file.write('validated.ntf');
file.write('structural-copy.ntf', PassThrough=true);
```

**Default validation** decodes each remaining image, checks the original and
edited headers against the samples and writes that image before releasing it.
The peak includes any already loaded arrays, metadata, directories, one
additional image and codec workspace. This works with MATLAB-only decoding.
It preserves unchanged compressed snapshots. Editing an NC grid recalculates
the padded output length. Clearing `abpp` with `NaN` derives precision from
the loaded samples. In that case final cross-image checks run after the
image bytes have been prepared, before publication.

**Structural copy** is an explicit choice for trusted pixel payloads.
`PassThrough=true` streams deferred bytes unchanged. It checks NC edge
padding, predictive JPEG masks and frame boundaries, or JPEG 2000 profile,
layer metadata, tile order, packet lengths and terminal markers. It uses
fresh structural checks even for indexed inputs. It skips entropy decoding,
sample precision and cloud-value checks. Corrupt sample data can therefore
survive a copy. The operation does not clear `PixelsDeferred` or imply full
validation. SNIP enforcement requires the default write. Changes to block
geometry, precision, justification, image category or band interpretation
require a full write. Already loaded or replaced images use their current
pixels or immutable compressed snapshots in either mode.

Both modes inherit the file's read limits. Override them for one write with
`MaxBytes`, `MaxPixels` and `MemoryWarningBytes`. The byte limit counts the
sum of deferred input payloads in this file, even when reblocking changes
the output length. The sample limit applies to a single deferred decode.
A structural copy consumes no sample budget. Neither mode fills the caller's
image arrays. For large individual blocks, use a frame or region read for
inspection before deciding whether to request full validation.

NFX closes the same-folder temporary file and rechecks deferred input
identities before publication. Failed preparation leaves an existing
destination intact. After replacing a source with `Overwrite=true`, read it
again to obtain current offsets. Coordinate concurrent access externally.

## Supported content

NFX supports unclassified headers. File, image, text and DES headers can
retain a two-letter classification system and a simple control and handling
code. For example, inspect `file.header.fsclsy` and `file.header.fsctlh`.
A handling code needs a system. Codes requiring additional fields, including
`CH` and `##`, and other populated security fields are outside this subset.
`MarkingsUnchecked` sets `metadata_complete=false` because NFX does not
interpret the markings or establish permission to share a file.

The [additional TRE guide](TRE_SUPPORT.md) lists the newer concrete schemas.
SECURA retains document bytes and validates its envelope, but external
security-document validation remains incomplete. Such files expose
`SecurityDocumentUnchecked` and `metadata_complete=false`, even if every
tag is recognized. Their valid stored content can still be rewritten.

SENSRB reading and writing also accept the documented
[level-8 scanner velocity deviation](README.md#known-sensrb-velocity-deviation):
Pushbroom and Whiskbroom records may omit module 10 while retaining level 8.

`sensor = file.images(1).SENSRB` consolidates continuation chunks into one
`sensor.time_stamped_data` entry per `time_stamp_type`. Types appear in their
first-seen order; time/value pairs retain their original order, including
duplicate timestamps. Module-12 uncertainty references address the merged
groups. Separate logical SENSRB attachments remain separate, and the image's
raw physical `tre_records` are unchanged. A producer can end a valid record
before the 99,985-byte SENSRB payload limit. NFX preserves those boundaries
and supported signed, padded or exponential numeric representations.
Continuation context, counts and field widths are still checked.

| Content | Reading behavior |
| --- | --- |
| Uncompressed imagery | Blocked B/F/T layouts, native unsigned samples, bands, frames, edge padding, multiple images |
| Image metadata | Comments, band fields, corners, stored ABPP/PJUST and display relationships |
| Quality/cloud imagery | Still unsigned PIXQUAL masks, CLOUD binary/percentage grids, PIXQLA associations and CSCCGA metadata |
| TREs | Concrete types and opaque unknown tags; repeated records, SENSRB continuation groups, wrappers and overflow ownership |
| Text | Supported STA text and subheaders, including text-only files |
| Generic DESs | Exact payload and supported subheader bytes; no semantic claim about arbitrary registered data |
| GLAS/GFM DESs | Typed CSATTB, CSEPHB, CSSFAB and CSCSDB layouts already supported by the writer |
| Predictive JPEG | Single-frame C5 and M5 MONO B and RGB P with embedded Huffman tables |
| JPEG2000 | Lossless NPJE/EPJE C8 with uniform 8–16 bit unsigned samples, including single motion frames |
| Collections | Original-resolution NC and single-frame C8 MIE collections, explicit members, manifests, quick looks and unavailable blocks |

Lengths, counts, conditional headers and source bounds are checked before
content is reconstructed. Supplied structural values must agree with the
decoded data. Known TRE payloads generally follow the NFX writer's canonical
rules. BNDPLC also accepts the variable decimal and exponent coordinate
representations defined by Appendix P, Table P-9a. Its counts and dimension
fields remain strict. Decoding produces editable numeric coordinates;
untouched attached records retain the original coordinate formatting.
Imported metadata retains its original extended/user/overflow partition
until attachments change. One overflow area per owner is supported. Imported
overflow DESs may be interleaved with ordinary DESs. NFX retains their order
and markings for unchanged layouts and recomputes references after edits.
Overflow markings belong to the TRE owner. Copying or replacing an image
or copying a text segment carries its overflow codes into the new file.
This also applies to motion blocks and quicklooks. The planner restores
the original partition after reassembling unchanged timing and catalog
records, even when the producer moved a small record into overflow.
After edits, surviving marked attachments stay in overflow. New records
after that boundary share the overflow DES and its codes. Removing all
marked attachments releases the codes for that area. Review markings
again after editing.
Band wavelengths can keep their original six-byte numeric formatting.
See [commercial metadata](TRE_SUPPORT.md#commercial-metadata) for the limited
import exceptions that produce warnings. Unsupported layouts and conflicting
fields produce a diagnostic.

TRE payloads, generic DES payloads and untouched compressed codestreams are
preserved. Native significant pixels, exact `uint64` timing, and metadata at
encoded precision survive a semantic write/read/write round trip. Whole-file
byte identity is tested in many cases but is not the public guarantee.

A recognized sensor DES name alone does not establish typed validity. Its
complete payload and association header must decode and validate before NFX
restores sensor verification. Otherwise it remains generic raw support data;
a model that requires that unverified descriptor fails full validation.

## Unknown TREs

An unrecognized tag is retained as an opaque `tre_record`: its six-character
tag, exact `uint8` payload, owner and insertion order survive reading and
writing. This also applies to unknown children of supported wrappers and to
overflow records. Opaque payloads can contain up to 99,999 bytes. Known
wrappers retain their existing size limits. Malformed envelopes, invalid
overflow pointers and malformed **known** payloads still fail reading.

`status.metadata_complete` is false when unknown TREs are present. Validation
reports also expose `complete=false` and `UnknownTRE` warnings. `valid=true`
then means the checked container and known fields pass; it does not establish
the meaning of the opaque bytes. Image model companion checks are deferred
for contexts containing unknown metadata, along with cross-image model
checks when metadata is incomplete. Ordinary writing permits this explicit
pass-through state. `SNIP_COMPLIANT=true` rejects incomplete metadata.

```matlab
image = file.images(1);
[view, found] = image.tre(1);
if found
    disp(view);                 % Shows the tag and lack of a decoder.
    raw = view.records;         % Independent homogeneous snapshots.
    payloadBytes = numel(raw(1).payload);

    % Remove an attachment while retaining the other file content.
    image = image.removeTRE(view.id);
    file = file.replaceImage(1, image);
end
```

For a deliberate format probe, copy a raw record, compare its payload length
with a known format, and change **the copy's** tag. For example, if you suspect
an RPC00B layout, `probe.tag = 'RPC00B'; disp(nfx.TRERecord(probe))` invokes
that decoder for inspection. `nfx.RPC00B.deserialize(probe.payload)` returns
an editable concrete value and success status. This never changes the original
attachment, infers an alias, or proves an undocumented format equivalent.
See [inspectTREPayload](examples/inspectTREPayload.m) for a bounded example.

## Decoder selection

Use the same API with or without optional binaries.

```matlab
[file, ok, status] = nfx.File.read('capture.ntf', ...
    Backend="matlab", readAll=true);
[file, ok, status] = nfx.File.read('capture.ntf', ...
    Backend="native", Threads=8);
[image, ok, status] = file.images(1).read(Backend="matlab");
```

| Backend | Pixel reads |
| --- | --- |
| `"auto"` | Default. Prefer a compatible decoder for the encoding and dimensions, otherwise use MATLAB. |
| `"matlab"` | Use MATLAB even when a binary is installed. |
| `"native"` | Require the applicable MEX. Missing support returns `MissingDependency`. |

The [native reader](native/README.md) handles uncompressed B, F and T
layouts, predictive JPEG and lossless NPJE/EPJE. The separate OpenJPEG MEX
can also supply a C8 decoder.
Metadata-only reads require neither binary. A selected decoder failure
ends the read. No other decoder is tried after a failure.

`Threads` defaults to 4. It controls parallel decoders and has no effect
on the single-threaded NC path. File, segment and collection reads accept
both options. A later explicit setting replaces the corresponding stored
choice for that call. Each deferred image keeps its choices when inserted
into another file. On the same call, `JPEG2000Backend` (`auto`, `native`,
`mex`, `matlab`) and `JPEG2000Threads` take precedence for C8 images.

## Predictive lossless JPEG

```matlab
[file, ok, status] = nfx.File.read('predictive.ntf', readSegment=1);
if ok
    image = file.images(1);
    pixels = image.data;
    blocks = image.compression.info;
    disp(blocks.predictors);
end
```

For C5 and M5, NFX reads 2–16 bit unsigned MONO (`IMODE=B`) and three-component
8-bit RGB (`IMODE=P`). It returns `uint8` for up to eight bits and `uint16`
otherwise. NBPP, ABPP, PJUST and the numeric samples are preserved. Block
dimensions of zero denote the full image extent along that axis. Edge
frames can be padded to the block size or cropped to the remaining extent.
The optional native decoder supports JPEG frame dimensions through 65,500
pixels per axis. For wider or taller frames, `auto` selects MATLAB up
front. The MATLAB implementation handles the full 16-bit dimension field.

Each stored block must have one SOF3 frame, one interleaved scan in frame
order, unit sampling and embedded DC Huffman tables. The first SOI must
be followed by a version 2 NITF APP6 describing process 14. NFX handles
predictors 1–7, row-aligned restart intervals and point transforms.
A nonzero point transform leaves the discarded low bits zero. NFX skips
APP7 directories and comments when decoding. It rejects LUTs, amplitude
remapping extensions, arithmetic coding and multiple scans.

The MATLAB path implements the predictive decoder directly. The optional
native reader uses libjpeg-turbo and checks the decoded differences against
the entropy stream. Both follow [ITU-T T.81, Annex H](https://www.w3.org/Graphics/JPEG/itu-t81.pdf),
[MIL-STD-188-198A, section 5.2.3.3 and Table XV](https://quicksearch.dla.mil/qsDocDetails.aspx?ident_number=113364)
and JBP 2025.1 section 5.13.2.37 and Table G-1. For precisions beyond the
older APP6 table's 8 and 12, the stream precision must agree with NBPP.

After loading, `image.compression` is an `nfx.LosslessJPEG` value. Its
`codestream` contains every original image data byte. Its `info` lists
zero-based byte offsets, lengths, predictors, point transforms and restart
intervals in block order. Metadata edits can reuse those bytes while the
encoding fields and component layout remain unchanged. NFX has no C5 or M5
encoder. `image = image.uncompress()` or assigning `image.data` selects NC.
When a left-justified sample needs a wider NC container, NFX keeps its
numeric value, sets PJUST to R and uses the old NBPP as ABPP.

The optional native reader distributes independent blocks over up to
`Threads` workers (default 4). The MATLAB decoder reads blocks serially.
Both return the same full-size significant pixel array in image order.

### M5 image data masks

```matlab
[file, ok, status] = nfx.File.read('masked.ntf', readSegment=1);
if ok
    image = file.images(1);
    mask = image.compression.info.mask;
    missing = image.padMask();
    values = image.data;
    valid = values(~missing);  % Monochrome example
end
```

`padMask()` returns a logical rows-by-columns array. It marks all
significant pixels in omitted blocks. The reader fills those pixels with
the declared TPXCD, or zero when no code is present. In stored blocks,
only those flagged by a TMR are searched for TPXCD. An RGB pixel must
match the code in every band. Ordinary zero-valued data in unmarked blocks
remain valid. The mask excludes block padding outside NROWS and NCOLS.
Calling the method on a deferred M5 image loads it temporarily. Other
encodings return an all-false mask.
The helper checks `MaxPixels` before allocating the logical array and
honors `MemoryWarningBytes`. With deferred M5 data the temporary image
read also applies the sample limit to all bands. The reader rejects
an empty pad table or a flagged block with no matching significant pixel.

Following JBP 2025.1 sections 5.12 and 5.13.3–5.13.4, `mask` keeps the
header fields and zero-based BMR and TMR values relative to IMDATOFF,
including the unsigned `0xFFFFFFFF` sentinel. The pad code is numeric
with its byte-container padding removed according to PJUST. The logical
vectors `omitted` and `hasPad` follow row-major block order. The snapshot
uses NaN offsets and zero lengths for omitted blocks. A rewrite keeps the
original mask bytes. Save the mask first if converting to NC or replacing
pixels, as both operations discard the encoding snapshot and mask.

## JPEG2000

The C8 reader accepts one original NPJE or EPJE J2KLRA anywhere in the image
TRE sequence. Imported streams use uniform unsigned precision from 8 through
16 bits. Eight-bit samples return as `uint8`. Higher precisions return as
`uint16` with the original numeric values and stored NBPP. New compression
still uses the full width of the input class.

The [supported profile](prototypes/openjpeg/README.md#implemented-configuration)
uses 20 layers and five decompositions. The reader permits different positive
layer targets, with the first 19 in nondecreasing order. The final target can
differ from the achieved rate. COMRAT must agree with the stored rate rounded
or truncated to tenths. The supported QCD layout uses two
guard bits and the nominal reversible exponent for each subband or one
additional range bit (ITU-T T.800, Table E.1 and section E.2). Tile, packet
and profile checks still apply.

When pixels are requested, `JPEG2000Backend='auto'` selects the first
compatible decoder in this order. The same choices apply to
`nfx.JPEG2000.decode(data, Backend=...)`.

1. The [native reader](native/README.md) uses OpenJPEG to decode one
   1024-square tile at a time per active decoder. It copies samples directly
   into MATLAB arrays and releases the tile's 32-bit component buffers.
2. The [original OpenJPEG MEX](prototypes/openjpeg/README.md#in-memory-mex-backend)
   decodes a full segment in memory. Choose `'mex'` to require this adapter.
3. MATLAB's `imread` decodes a temporary raw codestream file.
   Choose `'matlab'` to use this path regardless of installed binaries.

Selection checks whether the binary loads, reports the expected version
and supports the requested operation. An older OpenJPEG 2.5.4 adapter
can still decode full images even if it lacks the region operation.
For 9–15 bits, automatic selection skips gateways without extended precision
support. Rebuild the gateway to enable native decoding at those precisions.
An absent, unloadable or incompatible adapter is skipped in automatic
mode. Choose `'native'` to require either compatible compiled decoder,
or `'mex'` to require the original OpenJPEG adapter. File and segment
reads return `MissingDependency` if the requested support is unavailable.
Standalone `decode` raises an error on failure.

```matlab
[file, ok, status] = nfx.File.read('capture.ntf', ...
    JPEG2000Backend='native', JPEG2000Threads=8);
pixels = file.images(1).data;
[file, ok, status] = file.readAll();
```

The backend and thread count are retained for deferred reads, including
temporary `.data` reads. `readAll`, `readSegment`, and segment `read` accept
overrides for that operation. `MIECollection.read` forwards both options to
its files. The default reader thread count is 4. It controls only MEX
decoding. Metadata-only reads require no decoder.

For multi-image reads, the native reader groups consecutive entries in
the requested order that have the same C8 thread setting and need pixels.
Each group shares a single decode worker budget. In the multithreaded
codec path each active segment also needs a coordinating thread, including
the caller. The Windows builds ignore `OPJ_NUM_THREADS` to avoid creating
an extra pool at startup. The total process thread count also includes
MATLAB's own threads.
Already loaded images, other codecs and differing settings split groups.
If any member fails, the entire read is discarded. The diagnostic identifies
the first failed image in selection order by its file index.

Once decoding starts, a failure ends the read without retrying another
backend. Decoder corruption warnings count as failure. MATLAB caller
warning settings are restored. Loading a
selected image decodes its complete pixel array and needs memory for those
samples, compressed bytes, and codec workspace. Memory warnings include an
estimate for OpenJPEG's int32 component buffers but do not predict peak usage.

No OpenJPEG encoder is needed to read or rewrite an unchanged compressed
image. Its compression snapshot retains the original codestream, J2KLRA and
COMRAT; imported encoding metrics are empty because they are not on wire.
Replacing or editing `image.data` discards that snapshot. Compression after
a pixel edit is an explicit operation using the existing OpenJPEG prototype.
This host codec path is outside the Coder scope.

## A complete MIE collection

```matlab
[collection, ok, status] = nfx.MIECollection.read( ...
    'capture.c0i0.ntf');
if ~ok
    fprintf('%s: %s\n', status.code, status.message);
    return
end

files = collection.plan();
records = files(2).file.effectiveTREs(1, 1);
collection.blocks(1).image.header.icom = 'Reviewed acquisition';
collection.write('existing-output-folder');
```

The manifest's `FILE001`, `FILE002`, and subsequent text lists name the
members. Flat names are resolved relative to the manifest directory. NFX
does not scan a directory or guess missing members. Without a manifest,
supply an explicit cell or string vector of paths; order does not matter:

```matlab
members = {'capture.i2.ntf', 'capture.i1.ntf'};
[collection, ok, status] = nfx.MIECollection.read(members);
```

A scalar text path means a manifest; use `{filename}` for a one-member
explicit list. Supplied lists must agree with an included manifest. Files
must follow the writer's original-resolution naming scheme and have matching
collection definitions. A missing required file is different from a declared
`available=false` block: the former fails, while the latter is reconstructed.

Collection reading restores local templates, camera/layer/interval/block
relationships and timing. It binds all files before checking inherited
metadata and model relationships, then checks the reconstructed plan.
NFX keeps the producer's `FILEnnn` list boundaries and markings when
regenerating filenames if membership is unchanged and each list fits.
If the lists must be rebuilt and their markings differ, validation reports
`ManifestMarkings`. Edit the collection and replan to refresh inherited
metadata. Changing a bound `File` directly invalidates its captured
collection context.

### Process one block or frame at a time

The collection reader keeps its original eager default. With
`readAll=false`, it checks the manifest, member metadata, timing and
inherited context without reading imagery. This includes quick looks.

```matlab
[c, ok, status] = nfx.MIECollection.read('capture.c0i0.ntf', readAll=false);
assert(ok, status.message);
for k = find([c.blocks.available])
    image = c.blocks(k).image;
    for j = 1:image.number_frames
        [pixels, ok, status] = image.readRegion(Frame=j);
        assert(ok, status.message);
        % Process pixels here. The next read replaces this temporary array.
    end
end
```

For repeated access to a block, use `[c, ok, status] = c.readBlock(k)`.
The returned collection retains the selected image and its compression
snapshot when present. Check `c.pixelsLoaded` for the entire collection.
The block owns its timing separately. Use `c.plan()` for standalone member
files with their derived MTIMSA records and bound context.

`c.write(folder)` uses one deferred decode at a time. The file write options
also apply to `c.write(folder, PassThrough=true)`, with `MaxBytes` per
member and `MaxPixels` per decode. When any images are deferred, NFX stages
all members before replacing any of them. Allow space for a complete new
collection in the destination folder. Publication remains per file, with
the manifest last. A failure during publication reports completed paths.

### Inspecting one collection member

`File.read` can inspect each individual collection file without its peers.
All locally stored content is available, and local container structure is
checked. `file.context_complete` and `status.context_complete` are false:
cross-file model and context checks still need the complete collection.
`validate` reports `CollectionContextRequired`; writing and `effectiveTREs`
require collection binding. Use `MIECollection.read` to obtain the complete
semantic view. A successful local read does not invent absent inherited TREs.

## Limits and diagnostics

`File.read` accepts optional `MaxBytes` and `MaxPixels` budgets. Both default
to `flintmax`, so ordinary local files are not rejected by a small fixed cap.
Supply positive finite integer `double` values when explicit caps are needed.
These are limits, not preallocations or guarantees of available memory.

`MaxBytes` bounds retained metadata, selected encoded image payloads and
any optional index preparation in the initial read. Skipped image payloads
do not count. For later file methods
it bounds the newly requested encoded payloads. For `image.read()` it covers
the segment's payload. Small header rechecks are additional I/O. `MaxPixels`
counts all retained image samples after a file-level read, including each
band and frame. An image read counts only that segment. A
[region read](#read-a-region-or-overview) counts the encoded bytes fetched
and samples returned for that request. Initial budgets carry forward and
method options override them for that operation.

`MIECollection.read` defaults `MaxBytes`, `MaxPixels` and `MaxFiles` to
`flintmax`. Explicit limits apply across all members. The eager default
counts entire file lengths and all native samples. With `readAll=false`,
only metadata and file counts are charged. Later block and frame reads
inherit the original limits and charge each request separately.

All host read methods accept `MemoryWarningBytes`, defaulting to `4*2^30`
bytes (4 GiB). Above that estimate, warning `nfx:MemoryUsage` is issued and
processing **continues**. Use `Inf` to disable the warning, or a nonnegative
double threshold to choose another value. File reads retain the threshold
for later file/segment reads, including temporary `.data` access.

Estimates include retained native arrays, retained compressed streams,
known metadata buffers and staging space. The native C8 reader budgets
component buffers for tiles across a batch. The original MEX and MATLAB
paths budget full-image components for one segment.
Predictive JPEG also budgets the retained directory, M5 mask tables,
temporary plans and space for a fully padded block per requested worker,
up to the block count. Hardware concurrency can lower actual usage.
Skipped pixels are excluded. Collection estimates accumulate across members.
Codec workspace, MATLAB overhead, caller-held copies and other applications
can increase actual memory use. Warnings are advisory estimates, not an
available-RAM test or a guarantee against allocation failure. MATLAB's own
warning settings still apply, including caller settings that promote warnings
to errors. Explicit `Max*` budgets remain hard limits.

```matlab
[file, ok, status] = nfx.File.read('source.ntf', ...
    readAll=true, MaxBytes=2^30, MaxPixels=1e9);
```

Expected failure returns a fresh default scalar, `ok=false`, and `status`.
No partially recovered file is presented as a successful result.

| Status code | Meaning |
| --- | --- |
| `OK` | Stored content was reconstructed; check context completeness for a standalone MIE member |
| `InvalidInput` | Invalid path argument or limit |
| `MalformedFile` | Invalid lengths, bytes, relationships or detected codec corruption |
| `UnsupportedFeature` | Outside the supported encoding or organization |
| `ResourceLimit` | A configured source, sample or file-count budget was exceeded |
| `IOError` | Host file access, reading or codec staging failed |
| `SourceChanged` | A deferred source changed after its metadata was read |
| `MissingDependency` | The required host decoder is unavailable |
| `MissingFile` | A required collection member is absent |

`status.message` supplies detail. `path` identifies a source where available;
`scope` and `index` identify the affected owner or member. `offset` is a
zero-based source-byte offset, or `NaN` when unavailable. This differs from
the one-based payload cursor used by concrete TRE/DES deserialization.

## Validation boundaries

Generic read validity does not establish SNIP compliance or scientific
sensor-model accuracy. Request the supported profile checks separately:

```matlab
report = file.validate(SNIP_COMPLIANT=true);
```

Core code targets R2023b and later; local execution uses R2026a. Ordinary
native reading does not require GDAL or NITRO. The regression suite also
uses MathWorks `nitfread` as an independent still-image oracle and therefore
requires Image Processing Toolbox. JPEG2000 backend behavior is tested on
the local MATLAB installation.

Class structure, homogeneous TRE storage and explicit parse status preserve
the Coder design intent. Varying array dimensions and varying primitive
pixel classes are separate compilation questions. No local Coder license
is available; MATLAB execution and source review do not prove compiled
compatibility. Host filesystem, codec and publication services are excluded
from core generated-code claims.
