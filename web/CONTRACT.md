# NFX Web metadata contract, schema 1

The [TypeScript declarations](index.d.ts) define the complete public shape.
The ES module exports `createNfxMetadata({ wasmBytes })` and `NfxError`.
Initialization is asynchronous and accepts an ArrayBuffer or Uint8Array.
The package also supplies a raw WASM module and a standalone embedded
bundle. A caller can embed bytes in a worker. The reader never resolves
a URL, opens a network connection or loads a pixel codec.

## Operations

- `await reader.inspectNitf(file, { maxBytes })` indexes a File or Blob.
  The options argument is optional. It reports all segment bounds, basic
  file and image metadata, direct TRE envelopes and image SENSRB groups.
  Inspecting a group identifies its physical members without decoding
  their sensor fields. This inventory alone cannot establish validity.
- `await reader.readSensrb(file, { segment, attachment, maxBytes })`
  returns `{ sensor, audit }`. Both selectors are required positive safe
  integers. They count image segments in file order and direct logical
  SENSRB occurrences on that image, starting at 1. They are independent
  of display levels, TRE positions and MATLAB's transient attachment IDs.
  Missing, invalid, ambiguous and out-of-range selections fail explicitly.
- `reader.decodeSensrb(records, { maxBytes })` is synchronous and returns
  the same result for one attachment supplied in memory. The optional
  budget counts payload bytes. Supply a nonempty array of ordered
  Uint8Array views, one per physical payload. Exclude the 6-byte tag
  and 5-byte length. A second leader cannot join an existing attachment.

Segments, records, groups, samples, uncertainty entries and selectors
are 1-based. Byte offsets are 0-based. A file result uses absolute file
offsets, including for overflow. Detached offsets start at zero in each
payload and always carry a record number when attributable to an input.
Semantic errors identify the start of the affected field, even if only
its last digit differs. Missing data identifies the first unavailable byte.
The records list points to payloads after the envelope. All results own
their data and remain valid across further calls and memory growth.

## Bounded reads

Each call has an independent byte budget. An omitted limit imposes no
file-size policy. An explicit limit is a nonnegative safe integer. A
budget is charged before a read and includes repeated bytes. Inspection
reads structural header ranges, TRE envelopes and at most the first
discriminator byte of each SENSRB it indexes. Reading one sensor also
reads its selected payloads. Neither operation reads pixels, unrelated
DES bodies or other sensors' complete payloads. After inspection
on the same reader and native Blob or File object, selection can reuse
a private copy of record locations. A warm read charges only requested
payload bytes. Each inspection still reads the headers. A fresh Blob,
a copy sent through a worker message or a custom range provider may
require indexing again. The read budget includes all such requests.
Mutating an inventory never redirects a subsequent selection. Source
lengths and offsets must be exact safe integers, including beyond 4 GiB.
Physical SENSRB payloads have the NFX limit of 99,985 bytes. Unsupported
layouts or actual address-space limits produce explicit diagnostics.

Follow the MATLAB owner order of extended, user-defined, then overflow
records. With two overflow areas the extended overflow precedes the user
overflow. The graphics and text arrays list their own envelopes. A
direct leading instance starts an attachment. Only contiguous
continuations with matching repeated context extend it. Overflow pointers
must match the DES type, owner and item. Report unknown tags and their
locations without interpreting them. Nested wrappers, sensor-model
admission, writing and image decoding are outside schema 1.

## Values and provenance

All public MATLAB SENSRB property names are preserved. `cetag` is
`SENSRB`. `cel` is the original length for one record and null for a
split attachment. See `audit.records` for the individual lengths.

| Wire meaning | In memory | JSON |
| --- | --- | --- |
| Absent optional numeric field | null | null without a fill entry |
| Unknown numeric field | NaN | null with a numeric fill entry |
| Numeric zero (except the sigma sentinel below) | 0 | 0 |
| Blank or omitted scalar text | empty string | empty string |
| Unspecified all-dash text | empty string | empty string with a text fill entry |
| Empty group or inactive sample vector | empty array | empty array |

`audit.unknowns` retains each complete fill token with its raw text,
record, byte offset and JSON Pointer relative to `sensor`. Pointer array
tokens alone use zero-based JS array indices. Repeated continuation
context can give several entries for one path. To restore JSON, set the
identified numeric elements to NaN and retain all other nulls. Partial
dates keep their literal trailing dashes. Fixed-width sample and additional
parameter text rows retain their padding.

At `generation_count = 0`, ignore the generation date and time when
interpreting the sensor (Appendix Z §Z.5.1.5). Each may be a dash fill
or a populated field. Populated values retain their text and must match
the date and UTC time formats. A positive count requires both values.

Module 12 groups merge by type in first-seen order. Samples and duplicate
or nonmonotonic times keep their original order. Time stamps remain
relative to start time. Pixel groups and other repeated groups retain
their sequence. This decoder does not decide camera or timeline usability.

`audit.groups` maps each physical run in modules 11, 12, 13 and 15 to its
logical group and first logical sample. For physical sample `j` in a run,
the logical sample is `firstLogicalSample + j - 1`. Its first byte is
`offset + (j - 1) * stride`. Each physical group number restarts at 1 per
record and module.

The sensor holds resolved uncertainty references. For each supplied
side, `audit.references` preserves the original and resolved tokens
without field padding, token byte offset, and physical and logical target
indices. Scalar targets have null group and sample numbers. For example,
`12d3.2` may address `12d1.4` after consolidation. Appendix Z §Z.4.8.2
allows zero-padded loop counters. For example, `12d03.0002` identifies
the same physical sample. Preserve this spelling in `originalReference`.
Resolved references use unpadded counters. The missing second
side is recorded as a text fill. Under Appendix Z §Z.5.14.1, an encoded
zero sigma (absent second target or the same target) maps to the MATLAB
sentinel `1e-100`. Zero correlation between distinct targets stays zero.
A first-record uncertainty cannot
address a later continuation. The existing level-8 scanner velocity
exception applies. Omitted velocity remains absent.

## Diagnostics

File and initialization calls reject with `NfxError`. Detached decoding
throws it synchronously. Branch on the stable code. Messages are for
people. Unavailable locations and selectors are null.

| Code | Condition |
| --- | --- |
| InvalidInput | Wrong argument, selector type, value, budget or byte view |
| InvalidModule | Unusable or incompatible WASM |
| IOError | A requested file range is unavailable or short |
| ResourceLimit | Read budget or available implementation capacity exceeded |
| MalformedFile | Invalid structural field, bounds, TRE envelope or overflow ownership |
| UnsupportedFeature | Unsupported format, layout or container feature |
| MissingSelection | Missing selector or absent requested image or attachment |
| AmbiguousSelection | Selection would combine independent leaders |
| InvalidPayload | Invalid field, module, count, width or trailing content |
| InvalidContinuation | Orphan, conflicting repeated context or invalid continuation content |
| InvalidReference | Unresolvable or invalid uncertainty target |

No partial sensor is returned on failure. Decoding tests field structure,
conditional modules, numeric encodings and references. A decoded result
does not certify a complete file, classification markings or physical
camera consistency.
