# NFX test and compatibility notes

Run `runTests()` from the repository root in MATLAB. The runner discovers
the concrete test classes in [tests/nfx](nfx/). Their shared base class
`NfxTest` sets up isolated paths and temporary folders. See the
[coverage instructions](#coverage-review) for optional tests and reports.

For a separate MATLAB installation, build the [offline platform
kit](platform/README.md). It exercises the source suite and can run
the Coder probes on a licensed machine. `PublicApiTest` checks the
1.x entry points, `VersionTest` checks product and gateway identities,
and `SavedObjectTest` checks trusted v7 and v7.3 checkpoints.
`SensorParityTest` covers padded loop references and generation fields.
The [cross-runtime check](../web/README.md#matlab-reference-checks)
uses the same payloads with MATLAB and NFX Web.

The runner errors on invalid test files, failed tests, or incomplete tests.
Base MATLAB supplies `matlab.unittest` and statement coverage; Image Processing
Toolbox supplies `nitfread`, `nitfinfo`, and `isnitf` for NFX round trips. Tests
require no local reference library, design documents, GDAL, or NITRO.

See [reader interoperability and timing](interop/README.md) for an optional
independent reference corpus and reproducible public API benchmarks.

## What the suite checks

The [MATLAB TRE catalog](../TRE_SUPPORT.md#catalog) lists the public classes
and lookups. The suites below group related behaviors. A test class can
cover several tags, and one tag can have tests in several classes.

| Suite | Checks |
| --- | --- |
| `CoderKitTest` | All portable MATLAB reference probes, independent byte expectations, failure classification, source export, copied-folder execution, hashes and result archives without a Coder license |
| `TREDeserializeTest`, `TREInspectionTest` | Concrete byte round trips, malformed payloads and selectors, scalar missing results, stable IDs and order, nested wrappers, SENSRB continuations, independent copies, bounded display and exact uint64 metadata |
| `TREDecodeVariantsTest` | Optional groups, numeric precision, unknown fills, binary values, covariance layouts and continuation failures |
| `StorageShapeTest` | Varying comment counts, native image types and sizes, independent TRE payload lengths and owner stores |
| `PublishedTRETest`, `PublishedTREBoundaryTest` | Independent expected bytes, malformed fields, loop bounds, typed access and display, round trips, conditional fields, Unicode lengths, binary byte order, large offsets and covariance |
| `ImageIndexTest` | Deferred index creation, C5 and M5 addressing, budgets, stale sources and failure priority |
| `ReaderRobustnessTest`, `ReaderToolsTest` | Truncated directories and frames, malformed overflow, crop comparisons, codec limits and benchmark diagnostics |
| `ReaderScaleTest` (opt-in) | File offsets above 4 GiB, many segments, large masks, uncompressed images and five full-resolution NPJE planes |
| `InteroperabilityTest` | Pixel digests, independent expectations, negative controls and optional corpus comparisons by decoder |
| `ReaderIndexTest`, `NativePixelReaderTest` | Independent literal headers, source bounds, optional fields, B/F/T native samples, partial blocks and malformed layouts |
| `NativeReaderTest` | Decoder selection, MATLAB fallback, native parity, byte order, geometry, padding, argument validation and failure atomicity. Pass `NativeReader=true` for MEX tests. |
| `CommercialInteropTest`, `FileReadTest` | Unclassified marking bytes, matching SECURA copies, legacy CSPROA, PIAIMC and USE00A warnings, cloud imagery and interleaved overflow |
| `SensorInteropTest`, `SensorVelocityCompatibilityTest` | Early module-12 boundaries, alternate numeric spellings, exact replay, invalid continuations and the [level-8 scanner exception](../README.md#known-sensrb-velocity-deviation) |
| `OpenJPEGTest`, `OpenJPEGMexTest` (opt-in) | Codestream markers, exact sample recovery, reduced resolutions, snapshot edits, backend selection and decoder failures |
| `WaveletInteropTest` | Encoder-independent C8 packets, 8–16 bit decode, layer placement, region reads, unsupported variants and memory estimates |
| `JPEG2000BackendTest` | Automatic routing with missing, unloadable or incompatible binaries, explicit backend diagnostics, full and regional reads, and failure after a decoder has been selected |
| `NativeWaveletTest` | Mixed NPJE/EPJE segment reads, edge tiles, budgets, failure order and exact snapshots. Pass `NativeReader=true, OpenJPEG=encoder`. |
| `LosslessJPEGTest` | C5 SOF3, all 15 precisions and seven predictors, RGB, restart markers, point transforms, malformed data, deferred reads and exact rewrites |
| `MaskedJPEGTest` | M5 block and pad masks, omitted first or all blocks, pad codes and justification, native parallel errors and unchanged snapshots |
| `ImageRegionTest` | NC, C5 and M5 chips, source checks, frame and band order, mask offsets, byte and sample budgets, sequential scans, and failure atomicity |
| `WaveletRegionTest` | NPJE and EPJE chips from deferred images and snapshots, TLM offsets, reductions 0 through 5, partial tiles and per-backend parity. Pass `OpenJPEG=encoder` for the fixtures. |
| `ReaderMetadataTest`, `FileReadTest`, `DeferredReadTest` | Metadata-only and full reads, raw snapshots, overflow ownership, continuation groups, independent edits, failure location and retained completeness flags |
| `UnknownTRETest` | Opaque snapshots, owner/area preservation, wrappers, overflow, removal, incomplete semantic reports and independent DES invariants |
| `AdditionalTRETest` | Independent bytes for nine extensions, polygon topology, quality/cloud relationships, engineering types, XML CRC, SECURA envelope limits and file round trips |
| `GeoSDELoopTest` | Appendix P-13 and P-14 literal payloads with multiple sources and sensors, conditional measurements, mixed auxiliary formats, grid zones, polygon counts and insets |
| `MITOCALayoutTest` | Appendix O-1 shared component layout, look and volume selectors, index types, partial coordinates, zero-based offsets, truncated groups and 999 components |
| `BNDPLCTest` | Appendix P-9a coordinate representations, strict structural counts, physical limits, independent editable decoding and exact original payload preservation through file/image/wrapper round trips |
| `SensorDESReadTest` | Typed DES variants, header/payload agreement, raw-versus-verified trust, shared model associations and malformed support data |
| `JPEG2000ReadTest` | Deferred COMRAT and J2KLRA checks, both profiles, native pixels, untouched codestream preservation, codec failures and detected corruption warnings |
| `CompressedCollectionTest` | Both profiles, uint8/uint16 MONO/RGB/MULTI, single-frame timing, 20 independent frames, layer declarations, RSM sections/geometry/overflow, exact rewrites and C8 to NC to C8 conversions |
| `ReadMemoryTest` | Advisory warnings, deferred-read inheritance, native sample budgets, aggregate collections and invalid threshold diagnostics |
| `CompressedScaleTest` (opt-in) | One and twenty 5000-by-15000 uint16 frames: original dimensions, complexity level, native pixels and preserved compressed snapshots |
| `CollectionReadTest`, `CollectionManifestReadTest` | Complete collections and explicit lists, exact timing above flintmax, cross-file contexts, quick looks, missing/unavailable blocks, 650 members and FILE002 |
| `ReaderAcceptanceTest` | Supported RSM/ECF GLAS SNIP round trips, profile boundaries, preserving unrelated content during image edits and the public reading example |
| `RPC00BTest` | Exact field widths, signs, coefficient order, rounding, exponent limits, unset values, strict types, and nonzero normalization |
| `HeaderTest` | Required metadata, ASCII, dates, classification, representations, derived layout, and data replacement |
| `CompositionTest` | Value snapshots, native pixels, attachment IDs, removal/order, duplicates, TRE framing, and unsupported content |
| `WriterTest` | Independent header/length/TRE/pixel parsing, literal byte expectations, reader round trips, big-endian uint16, edge padding, and determinism |
| `LayoutTest` | Band and dimension boundaries, complexity levels, padded lengths, and limits checked without huge pixel allocations |
| `FileSystemTest` | Overwrite opt-in, validation/SNIP failures, short writes, open/close/position/publication failures, read-only targets, cleanup, and destination rechecks |
| `ABPPTest` | Every uint16 bit boundary, cached-statistics refresh, explicit precision, left justification, padding, and unchanged serialized samples |
| `ContainerTest` | Mixed images/text/DESs, text-only files, exact ordering and bytes, display references, corners/comments, snapshots, and later-segment failures |
| `OverflowTest` | Whole-record placement, all owner types, capacity boundaries, derived DES indices, order, determinism, and corrupted-reference detection |
| `SegmentCountTest` | Image/text/DES count limits and complexity transitions, including derived overflow in the DES limit |
| `SpectralTRETest`, `MATESATest` | Literal dataset/corner/chip bytes, relationship types, encodings, counts, identifiers, and placement |
| `BandMetadataTest` | BANDSB masks, floating-decimal precision, big-endian binary32, every defined band group, auxiliary I/R/A data, and payload boundaries |
| `HistoryTest`, `AirborneTRETest` | Processing-event conditions and chronology, aircraft/acquisition fields, registered codes, required comments, and fixed byte layouts |
| `IlluminationTest` | Every ILLUMB mask group, band/set/other-source ordering, scientific values, unknowns, partial coordinates/times, datum codes, and length limits |
| `MotionTRETest`, `FrameTimingTest` | Camera sets, intervals, mapping, native uint64 timing at all eight byte widths, temporal order, unavailable/unused blocks, and limits |
| `MICIDATest` | Ten published MIIS examples, independent permutation-table checks, all usage bytes, UUID formats, case and uniqueness, count/exact payload limits, repeated instances, file overflow and pixel readback |
| `WrapperTest` | Context grammar, nesting, effective owners, asynchronous/frame restrictions, child lengths, snapshot precedence, and removal |
| `SensorTest`, `SensorFieldTest`, `SensorContinuationTest`, `SensorSeriesReadTest` | All 15 SENSRB modules, dynamic fields, numeric limits, attitude rounding, uncertainty indices, content prerequisites, continuation boundaries, series regrouping, loop limits and reader round trips |
| `RSM*Test` | The eight [Set AB records](../README.md#replacement-sensor-models), coefficient and grid order, coordinate domains, adjustment and covariance definitions, PSD/PD checks, complete-set identities, chip mappings, alternate editions, covariance union, section overflow and reader round trips |
| `CSEXRBTest`, `ExploitationTest`, `RollingShutterTest`, `WarpingTest` | Current exploitation fields and reserved area, criteria/metric registries, exact timing integers, corner order, polynomial order and conditional sensor fields |
| `SensorDESHeaderTest`, `AttitudeTest`, `EphemerisTest`, `EarthOrientationTest` | Typed snapshot proof, UUID/header limits, version/coordinate variants, exact Julian epochs, JPL normalization, sample counts, optional derivatives and independent bytes |
| `FieldAlignmentTest`, `TelescopeOpticsTest` | Scanner pairs, framing grids, calibration/homography arrays, per-frame/time transforms, focal/time counts, ordering and conditional fields |
| `GLASCorrelationTest`, `SensorErrorGroupTest`, `CalibrationErrorTest`, `CovarianceDESTest` | All covariance allocations, correction posts, five time-sync layouts, upper triangles, unmodeled grids, SPDCF families/weights, internal references, direct adjustments and current reserved-area bytes |
| `GLASContainerTest`, `GLASFileTest`, `ImageBandFieldsTest` | Extended/user/overflow area order, preserved records, typed snapshots, forward/display/shared UUID associations, original/chipped geometry, band units/identities, warping, frame counts, target fields, generic partial models and reader round trips |
| `MotionStorageTest`, `MotionBlockTest` | B/F/T frame order, exact block bytes and padding, native types, motion complexity limits, uint64 products beyond native range, calendar rollover and block boundaries |
| `MIECollectionTest`, `MIEManifestTest`, `MIEQuicklookTest` | Runtime cameras/layers/intervals, deterministic file names, complete shared catalogs, FILE001/002 reconstruction, missing blocks, supplied quick looks, full preflight and partial-publication recovery diagnostics |
| `FrameContextTest`, `CollectionContextTest` | Physical byte precedence across inline/user/overflow areas, exact asynchronous times, image/frame/collection index bounds, wrapped RSM/GLAS models, foreign manifest metadata, snapshot integrity and ambiguous cross-file override rejection |
| `SNIPProfileTest` | Selected MSI profile, required records, citation bytes, symmetric/asymmetric bands, identity/time/lineage checks, mono/RGB quick looks, crop parents, RSM covariance, ECF frame/scanner GLAS timing, explicit unsupported paths and protected writing |

`helpers/inspectNITF.m` independently parses fixed specification offsets and reconstructs pixels without calling NFX serialization or layout helpers. Fixture RPC values are synthetic; these tests establish encoding behavior, not camera-model accuracy or general NITF/SNIP conformance.

Actual Coder generation runs separately through `runCoderTests`, documented
in the [portable kit guide](../CODER_TESTS.md). The ordinary regression suite
checks its MATLAB references and harness only; it does not claim generated
execution. Missing Coder prerequisites remain incomplete in the portable
suite, with explicit outcomes and a result archive.

`helpers/inspectContainer.m` walks segment tables and optional fields independently, checks byte lengths and ordering, follows overflow references, and verifies that every overflow DES has exactly one matching owner. Literal tests cover representative headers and both inline/overflow boundaries. Generic synthetic DES fixtures exercise container bytes without claiming a registered support-data model.

`helpers/inspectBANDSB.m` and `helpers/inspectILLUMB.m` independently walk all selected fields and require exact end-of-payload alignment. Other TRE suites compare literal field bytes, including mixed-record container output. Synthetic scientific fixtures establish encoding and validation behavior; they do not establish sensor-model accuracy or the truth of provider metadata.

`helpers/inspectSENSRB.m` independently walks the 15 modules and decodes typed time/pixel loops using the published field widths. Continuation tests reconstruct all original samples across records, including repeated times and more than 9,999 values or 99 groups. Separate assertions check literal minimum/maximum sizes, required inherited context, first-instance static data, atomic removal, and rejection of uncertainty indices that would refer to a moved sample. No interpolation or sensor fitting is claimed.

GLAS/GFM tests use literal field expectations, `inspectCSEXRB`, a separate full-covariance cursor oracle, and complete file reconstruction through `inspectContainer`. The latter walks both user-defined and extended areas and verifies each overflow owner. Tests include scanner/framer products and a standalone synthetic example. They do not evaluate GSET/PMA/DGA scientific conformance or geolocation accuracy. The optional current CSCSDB adjustment-correlation area is tested against its explicit byte-count markers; the contradictory packing/minimum-length statements remain documented and cannot establish profile conformance.

`helpers/decodeMotion.m` reconstructs native motion frames from literal NITF
offsets and an independent block, frame and band loop. Tests use small byte
strings and multiple native types. MathWorks reader round trips cover still
images and quick looks. Timing expectations include integer products above
2^53 and UINT64_MAX. The writer manifest test checks 420 filename entries.
The reader integration test writes and reads 650 members across FILE001 and
FILE002. A read-only destination exercises partial publication while
preserving the prior manifest.

## Profile requirements and test mapping

The format suites check conditional fields and byte order. Profile tests
check relationships across records using self-contained synthetic fixtures.
The [optional corpus](interop/README.md) runs separately when selected.

| Pinned requirement | Implementation and regression evidence |
| --- | --- |
| JBP 2025.1 ABPP/PJUST; native sample preservation | `ABPPTest`, `WriterTest`: integer boundaries, explicit overrides, justification, padding and independent bytes |
| JBP segment tables, extension ownership and whole-TRE overflow | `ContainerTest`, `OverflowTest`, `SegmentCountTest`: mixed files, exact sizes/order, each owner and protected preflight |
| SNIP 1.2 CN1 Tables 6-5, 9-1, 10-5; sections 8-10 | `SNIPProfileTest`: required spectral metadata, first spectral IDLVL, supplied quick looks, source association, mono/RGB comments, multiple image identities and actual filename |
| SNIP Table 17-1, sections 17.1 and 10.7.4 | `BandMetadataTest`, `SNIPProfileTest`: CWAVE/FWHM, NOM_WAVE/bounds, wavenumber conversion, nanometer display fields, known spacing and wavelength order |
| SNIP sections 15, 17.6-17.7, 21.2.1.3 | `AirborneTRETest`, `HistoryTest`, `IlluminationTest`, `SNIPProfileTest`: catalog fields, dates, registered processing comments, datums and sensor angles; multiple illumination instances |
| SNIP section 18 and Table 18-3 | `SNIPProfileTest`: literal pinned citation, unknown certification, CR/LF termination, additional citations, ordering and attachment |
| SNIP section 20.1 | `SNIPProfileTest` and RSM/chip suites: integer crop mapping, processing event, PARENT FTITLE/ISORCE lineage and original-image domains |
| SNIP Table 7-2 and section 16.12 | `SNIPProfileTest`, `RSM*Test`: adjusted/nonadjusted companions, unique supplied model editions, complete polynomial/grid sets and supplemental models |
| SNIP sections 7.2.1 and 6.6; GLAS/GFM Appendix M | `SNIPProfileTest`, GLAS suites: ECF, UUID companions, scanner/frame acquisition timing, support-sample coverage and optional reserved-area rejection |
| SNIP section 7.2.3; SENSRB Appendix Z | `SensorContinuationTest` implements generic splitting; `SNIPProfileTest` explicitly rejects SENSRB as the sole SNIP path without the separately distributed mensuration profile |
| MIE4NITF 1.3.3 section 6, Tables 14-15; Appendix AF | `MotionStorageTest`, `MotionBlockTest`, `MIECollectionTest`: original-resolution NC, B/F/T layout, native data, complexity levels, runtime camera/layer/set/interval counts and exact timing |
| MIE4NITF 1.3.3 sections 6.9.4.4 and 9.2; Appendix AF AF5.1/AF5.7 | `CompressedCollectionTest`: single-frame C8, formal decoder/profile/class declarations, actual motion timing, legacy complexity levels and independent reader round trips |
| MIE sections 6.11-6.12; requirements 99, 103, 105, 109, 110, 116, 121 | `MIECollectionTest`, `MIEManifestTest`, `MIEQuicklookTest`: complete shared catalogs, canonical names, missing blocks, manifest mappings, FILE001/002 whole-entry splits and quick-look scopes |
| Appendix AF context/override semantics | `FrameContextTest`, `CollectionContextTest`: physical precedence, frame/time boundaries, nested scopes, cross-file targets and explicit ambiguous-override failure |
| MISB ST 1204.3 Appendix E and Table 14 | `MICIDATest`: all ten published MIIS examples and a separately implemented permutation oracle |

### Interpreting the references

- The generated SNIP citation uses the document identity **1.2 CN1, 29 February 2024**.
- Appendix X's band field definitions and sections X.6.3/X.7.4, plus SNIP Table 17-1 and its explicit symmetric mask 293601280, require CWAVE with FWHM. Appendix X Table X9 requirement 4 contradicts those definitions by calling bit 23 asymmetric. Encoding and tests follow the consistent field definitions and the explicit SNIP mask.
- MIE section 6.12 prose says FLSTnnn; normative requirement 116 says FILEnnn. Output uses FILE001, FILE002, etc.
- The current Appendix M explicit CSCSDB adjustment-correlation fields conflict with older zero-reserved packing/minimum-length statements. Generic bytes follow the counted field definitions. That optional area fails the sole GLAS SNIP path until the conflict is resolved.
- CSDIDA Appendix AS identifies 9I as airborne/WAMI and AU as Aurora. The selected airborne profile uses 9I; other airborne registrations require a verified catalog update.

`MIECollection.validate` checks the complete supported NC/C8 collection, including generated imagery and manifest distinctions. `File.validate` alone checks an individual generic NITF file; it cannot establish a complete external collection. An individually imported NFX MIE member exposes stored content with `context_complete=false` and requires `MIECollection.read` before full context/model validation or writing. Profile checks do not prove scientific calibration/geolocation, truthful provider declarations, actual image-center targeting, inherited parent metadata or external certification. SENSRB-only SNIP mensuration remains blocked by the unavailable NGA profile; independent RSM/ECF GLAS cases are implemented.

## Coverage review

For the measured release results and their scope, see the
[1.0.0 coverage manual](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Coverage.pdf).
Use the [MATLAB test plan](../manuals/NFX-MATLAB-Test-Plan.tex) and
[native test plan](../manuals/NFX-Native-Test-Plan.tex) to reproduce the
corresponding checks. Test counts depend on the revision and enabled options.

```matlab
results = runTests(Coverage=true);
```

The [runner](../runTests.m) measures all MATLAB source under `src/+nfx/`,
including private helpers. Open `coverage/nfx/html/index.html` for the
line report or use `coverage/nfx/cobertura.xml` for automated processing.
The reports are local and ignored by Git. Record the revision, MATLAB
release and options alongside any measurements you compare.

| Option | Additional checks |
| --- | --- |
| `OpenJPEG=encoder` | Windows executable tests. The default path comes from `NFX_OPENJPEG`. See [OpenJPEG setup](../prototypes/openjpeg/README.md#try-it). |
| `OpenJPEGMex=true` | [In-memory OpenJPEG gateway](../prototypes/openjpeg/README.md#in-memory-mex-backend) |
| `NativeReader=true` | [Native reader gateway](../native/README.md#windows-mex) |
| `Corpus=manifest` | [Independent reader fixtures](interop/README.md) |
| `LargeData=true` | Large offsets, images, masks and [compressed collections](#opt-in-large-compressed-collection) |

A test with multiple tags requires all corresponding options. For example,
the executable and MEX comparisons require both `OpenJPEG=encoder` and
`OpenJPEGMex=true`. The MATLAB runner measures MATLAB source. The native
coverage procedure measures C++ separately.

A covered line can contain an untested branch. Decision and condition
metrics require [MATLAB Test](https://www.mathworks.com/help/matlab/ref/matlab.unittest.plugins.codecoverageplugin.forfolder.html).
Defensive branches include attachment ID exhaustion at `flintmax` and
the private decimal formatter's width guard. The suite exercises file
publication failures but does not simulate power loss, platform crashes
or simultaneous writers.

For TRE coverage, `UnknownTRETest` includes opaque binary snapshots on
file, image and text owners, nested records, manual tag probes, overflow
up to 99,999 payload bytes and strict SNIP refusal. Malformed framing and
malformed known payloads remain read failures. `AdditionalTRETest` checks
the STANAG CRC vector, engineering conversions, polygon topology, cloud
references and quality-image associations.

## Deferred I/O and structural transfer

`DeferredWriteTest` compares default segment-at-a-time output against
independent checks and original bytes. Cases cover reblocking, ABPP,
mixed loaded and deferred images, trusted structural copies, source
changes, late corrupt blocks and injected write failures.
`ReaderAcceptanceTest` repeats SNIP checks from deferred files.
`JPEG2000ReadTest` mutates final tile-part fields for both profiles.
Exact external fixtures are written through both deferred modes as
well as the eager path.

`ImageRegionTest` compares selected F/T frame planes with array slices.
`CollectionReadTest` defers the complete collection, including quick looks,
and checks aggregate metadata budgets, block retention, timing, availability
and all-member staging before publication. `CompressedCollectionTest` and
the opt-in scale classes extend these checks to single-frame C8 blocks.
See the [isolated measurements](interop/README.md) for comparisons of
eager, streamed and structural writes.

## Opt-in large compressed collection

`runTests(OpenJPEG=encoder)` includes the bounded compressed collection
matrix and a 20-frame sequence of small images. It excludes `LargeData` tests.
Use `runTests(OpenJPEG=encoder, LargeData=true)` to include one and twenty
5000-by-15000 `uint16` frames. Twenty frames use 3 GB for source pixels
alone. The round trip retains the source and decoded arrays, codestreams
and codec workspace. Allow ample free RAM and temporary disk space. The
single-frame test includes an independent `nitfread` check. Synthetic ramps
verify scale and exact pixels. Compression ratios depend on image content.

## Memory observation

Run the memory helper in MATLAB on Windows.

```matlab
addpath(fullfile('tests', 'nfx'));
observations = measureMemory();
```

This creates an 8192 × 8192 uint16 image (128 MiB), observes process memory before/after attachment, metadata/TRE edits, file composition, validation, and writing, then removes its output. These observations can miss transient peaks and are not performance assertions. Pixel writes use block-sized native arrays and byte buffers; metadata operations do not intentionally copy or convert the whole image.

Run [`observeOpenJPEG(encoder)`](../examples/observeOpenJPEG.m) to record
synthetic codec timings, temporary bytes and changes in MATLAB memory.
This measurement excludes transient peaks and memory in the encoder process.

## Release and Coder review

NFX 1.0.0 was developed and tested with MATLAB R2026a Update 4 on Windows. R2023b is the target minimum but has not been executed. The test helper for open file handles uses `openedFiles` on R2024a+ and the earlier `fopen('all')` API on R2023b. No R2025a live-script format or newer argument syntax is required by implementation.

Implementation retains generation intent, with no imports or extrinsic fallbacks. The host-only `publishCollection` helper isolates try/catch for precise partial-publication diagnostics; metadata, planning, validation and pixel/byte paths retain applicable annotations. Native pixel types, homogeneous serialized TRE records, typed segment arrays, fixed coefficient vectors, explicit byte assembly, and ordinary validation structs avoid unnecessary image conversion. ABPP reductions use native blocks of at most 65,536 samples and cache their scalar statistics.

Use the [portable Coder kit](../CODER_TESTS.md) to check compilation and
generated-byte parity on a licensed installation. The following issues
still require verification.

- `File.write` uses [`tempname`](https://www.mathworks.com/help/matlab/ref/tempname.html), which has no documented C/C++ generation support. Temporary creation needs a supported target implementation that preserves destination protection; replacing it with an unchecked fixed filename would weaken behavior.
- [`movefile` generation](https://www.mathworks.com/help/matlab/ref/movefile.html) has directory restrictions and platform-dependent behavior. Generated publication/overwrite/error semantics require verification on the actual target.
- Generated entry points must establish pixel class, text representation, and variable-size bounds for image arrays, metadata, issue collections, and ordered TRE records. Runtime-varying counts are intentional; no one-property-per-TRE layout or global fixed count is assumed.
- Object arrays, dependent properties, name-value/property validation, cleanup ownership, and variable-sized reports need actual compiler checks. Source annotations and a clean Code Analyzer run do not establish compiled support.
