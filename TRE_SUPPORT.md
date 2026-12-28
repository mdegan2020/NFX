# MATLAB TRE support

NFX provides **94 concrete tagged record extension (TRE) classes**. Find a
tag in the [catalog](#catalog) to see where you can retrieve it. Select the
tag name to open its MATLAB class, including its fields and methods.

- [Look up a record](#lookup-and-editing) or [resolve frame metadata](#placement-and-special-handling)
- [Build repeated fields](#working-with-repeated-fields) or [decode engineering data](#engineering-data)
- [Check validation limits](#validation-boundaries) or [handle unknown tags](#remaining-definitions)

## Catalog

**File**, **Image** and **Text** correspond to [`nfx.File`](src/+nfx/File.m),
[`nfx.ImageSegment`](src/+nfx/ImageSegment.m) and
[`nfx.TextSegment`](src/+nfx/TextSegment.m). **Yes** means the owner has a
direct typed lookup and accepts the tag subject to its placement rules.
A dash means there is no direct typed lookup. See
[placement rules](#placement-and-special-handling) for exceptions and
[validation limits](#validation-boundaries) for unchecked relationships.

This inventory covers the MATLAB API. The [GLAS/GFM](README.md#glasgfm-metadata)
classes `CSATTB`, `CSCSDB`, `CSEPHB` and `CSSFAB` describe data extension
segments (DESs) and have their own API. The [browser reader](web/README.md)
has a separate metadata contract.

| TRE | File | Image | Text | Purpose |
| --- | :---: | :---: | :---: | --- |
| [ACCHZB](src/+nfx/ACCHZB.m) | — | Yes | — | Horizontal positional accuracy by region |
| [ACCPOB](src/+nfx/ACCPOB.m) | — | Yes | — | Horizontal and vertical positional accuracy by region |
| [ACCVTB](src/+nfx/ACCVTB.m) | — | Yes | — | Vertical positional accuracy by region |
| [ACFTB](src/+nfx/ACFTB.m) | — | Yes | — | Aircraft, sensor and image spacing (five-letter tag padded with a space) |
| [AIMIDB](src/+nfx/AIMIDB.m) | — | Yes | — | Additional airborne image acquisition identifiers |
| [ASTORA](src/+nfx/ASTORA.m) | — | Yes | — | Radar spot and swath geometry |
| [ATTPTA](src/+nfx/ATTPTA.m) | Yes | Yes | — | [Attributed image points](#relationships-that-need-external-checks) |
| [BANDSB](src/+nfx/BANDSB.m) | — | Yes | — | [Spectral bands, masks and auxiliary parameters](README.md#spectral-and-motion-metadata) |
| [BCHIPA](src/+nfx/BCHIPA.m) | — | Yes | — | [Band processing provenance and correspondence](#relationships-that-need-external-checks) |
| [BLOCKA](src/+nfx/BLOCKA.m) | — | Yes | — | Image blocks, precise parent corners and radar-specific fields |
| [BNDPLB](src/+nfx/BNDPLB.m) | Yes | Yes | — | Bounding polygon coordinates |
| [BNDPLC](src/+nfx/BNDPLC.m) | Yes | Yes | — | [2-D or 3-D polygon rings, units and nesting](#geosde-polygons) |
| [CAMSDA](src/+nfx/CAMSDA.m) | Yes | — | — | Camera-set layout and layer definitions |
| [CCINFA](src/+nfx/CCINFA.m) | Yes | Yes | Yes | [Country-code equivalences and optional encoded detail](#relationships-that-need-external-checks) |
| [COMNTA](src/+nfx/COMNTA.m) | Yes | Yes | Yes | Unicode comments associated with a file or segment |
| [CONTXA](src/+nfx/CONTXA.m) | Yes | Yes | — | [Metadata for selected file, image, frame or collection contexts](#placement-and-special-handling) |
| [CSCCGA](src/+nfx/CSCCGA.m) | — | Yes | — | [Cloud grid registration, dimensions and pixel codes](#quality-and-cloud-images) |
| [CSCRNA](src/+nfx/CSCRNA.m) | — | Yes | — | Image corner coordinates and heights in WGS 84 |
| [CSDIDA](src/+nfx/CSDIDA.m) | Yes | — | — | Dataset identification and processing history |
| [CSEPHA](src/+nfx/CSEPHA.m) | — | Yes | — | [Commercial sensor ephemeris samples](#relationships-that-need-external-checks) |
| [CSEXRA](src/+nfx/CSEXRA.m) | — | Yes | — | Commercial exploitation reference metadata |
| [CSEXRB](src/+nfx/CSEXRB.m) | Yes | Yes | — | [Image plane and GLAS/GFM model references](README.md#glasgfm-metadata) |
| [CSPROA](src/+nfx/CSPROA.m) | — | Yes | — | Commercial processing indicators and [legacy import layout](#commercial-metadata) |
| [CSRLSB](src/+nfx/CSRLSB.m) | — | Yes | — | Rolling-shutter corner times for a framing sensor |
| [CSSFAA](src/+nfx/CSSFAA.m) | — | Yes | — | Sensor field alignment metadata |
| [CSWRPB](src/+nfx/CSWRPB.m) | — | Yes | — | Warping polynomials for line scanners and framers |
| [ENGRDA](src/+nfx/ENGRDA.m) | Yes | Yes | Yes | [Ordered engineering descriptors, data bytes and typed conversions](#engineering-data) |
| [EXOPTA](src/+nfx/EXOPTA.m) | — | Yes | — | Optical exploitation usability metadata |
| [EXPLTB](src/+nfx/EXPLTB.m) | — | Yes | — | Radar exploitation information |
| [FACCBB](src/+nfx/FACCBB.m) | — | Yes | — | Feature attribute and value codes |
| [FASYWA](src/+nfx/FASYWA.m) | Yes | Yes | — | [Asynchronous metadata for a time interval](#placement-and-special-handling) |
| [FCRNSA](src/+nfx/FCRNSA.m) | [Conditional](#placement-and-special-handling) | Yes | [Conditional](#placement-and-special-handling) | WGS 84 corners, heights and prediction flag |
| [FREESA](src/+nfx/FREESA.m) | Yes | Yes | Yes | Free-space bytes in a permitted NITF metadata area |
| [FSYNWA](src/+nfx/FSYNWA.m) | [Lookup only](#placement-and-special-handling) | Yes | — | [Metadata for consecutive image frames](#placement-and-special-handling) |
| [GEOLOB](src/+nfx/GEOLOB.m) | — | Yes | — | Local geographic coordinate grid |
| [GEOPSB](src/+nfx/GEOPSB.m) | Yes | Yes | — | Coordinate system, units, datum and grid codes, including legacy codes |
| [GRDPSB](src/+nfx/GRDPSB.m) | — | Yes | — | Location-grid references |
| [HISTOA](src/+nfx/HISTOA.m) | — | Yes | — | Image processing events in chronological order |
| [ICHIPB](src/+nfx/ICHIPB.m) | — | Yes | — | Mapping between chipped and original image coordinates |
| [ILLUMB](src/+nfx/ILLUMB.m) | Yes | Yes | — | [Spectral, spatial and temporal illumination](README.md#spectral-and-motion-metadata) |
| [IOMAPA](src/+nfx/IOMAPA.m) | — | Yes | — | Input/output mapping for methods 0 through 3 |
| [ISACPA](src/+nfx/ISACPA.m) | — | Yes | — | Inverse synthetic aperture radar collection parameters |
| [ISASIA](src/+nfx/ISASIA.m) | — | Yes | — | Inverse synthetic aperture radar sensor information |
| [ISATPA](src/+nfx/ISATPA.m) | — | Yes | — | Inverse synthetic aperture radar target parameters |
| [J2KLRA](src/+nfx/J2KLRA.m) | — | [Derived](#placement-and-special-handling) | — | [Original NPJE or EPJE layer information](#placement-and-special-handling) |
| [J2KLRB](src/+nfx/J2KLRB.m) | — | Yes | — | [Caller-supplied JPEG 2000 codestream and layer metadata](#relationships-that-need-external-checks) |
| [MAPLOB](src/+nfx/MAPLOB.m) | — | Yes | — | Local map coordinate grid |
| [MATESA](src/+nfx/MATESA.m) | Yes | Yes | — | Related file and image segment identifiers |
| [MENSRB](src/+nfx/MENSRB.m) | — | Yes | — | Airborne radar mensuration metadata |
| [MICIDA](src/+nfx/MICIDA.m) | Yes | — | — | [Camera UUIDs and MIIS core identifiers](README.md#spectral-and-motion-metadata) |
| [MIMCSA](src/+nfx/MIMCSA.m) | Yes | — | — | [Motion imagery collection summary for one layer](README.md#motion-collections-and-manifests) |
| [MITOCA](src/+nfx/MITOCA.m) | Yes | — | — | Multiple-image table of contents |
| [MSTGTA](src/+nfx/MSTGTA.m) | — | Yes | — | Planned targets, distinct active target numbers and empty placeholders |
| [MTIMFA](src/+nfx/MTIMFA.m) | Yes | — | — | Camera temporal blocks and the image segments that store them |
| [MTIMSA](src/+nfx/MTIMSA.m) | — | Yes | — | [Frame timing and camera identity for one image segment](README.md#spectral-and-motion-metadata) |
| [MTIRPB](src/+nfx/MTIRPB.m) | Yes | Yes | — | Moving target reports |
| [NBLOCA](src/+nfx/NBLOCA.m) | — | Yes | — | [Relative byte offsets of image blocks or frames](#relationships-that-need-external-checks) |
| [PATCHB](src/+nfx/PATCHB.m) | — | Yes | — | Radar image patch metadata |
| [PIAEQA](src/+nfx/PIAEQA.m) | — | Yes | Yes | Imagery access equipment metadata |
| [PIAEVA](src/+nfx/PIAEVA.m) | — | Yes | Yes | Imagery access event metadata |
| [PIAIMC](src/+nfx/PIAIMC.m) | Yes | Yes | — | Imagery access image metadata and [SATTRACK handling](#commercial-metadata) |
| [PIAPEB](src/+nfx/PIAPEB.m) | — | Yes | Yes | Imagery access person metadata |
| [PIAPRD](src/+nfx/PIAPRD.m) | Yes | — | — | Imagery access product metadata |
| [PIATGB](src/+nfx/PIATGB.m) | — | Yes | Yes | Imagery access target metadata |
| [PIXMTA](src/+nfx/PIXMTA.m) | — | Yes | — | [Pixel metrics and associated image references](#relationships-that-need-external-checks) |
| [PIXQLA](src/+nfx/PIXQLA.m) | — | Yes | — | [Pixel quality conditions, modifiers, display levels and wavelengths](#quality-and-cloud-images) |
| [PRJPSB](src/+nfx/PRJPSB.m) | Yes | Yes | — | Projection parameters and false origin |
| [REGPTB](src/+nfx/REGPTB.m) | — | Yes | — | Geographic registration points |
| [REGPTC](src/+nfx/REGPTC.m) | — | Yes | — | [Registration points with accuracy values](#working-with-repeated-fields) |
| [RELCCA](src/+nfx/RELCCA.m) | Yes | Yes | Yes | Release authority and country codes |
| [RPC00B](src/+nfx/RPC00B.m) | — | Yes | — | [Rational polynomial camera coefficients and normalization](README.md#example) |
| [RSMAPA](src/+nfx/RSMAPA.m) | — | Yes | — | [Indexed RSM parameter adjustments](#relationships-that-need-external-checks) |
| [RSMAPB](src/+nfx/RSMAPB.m) | — | Yes | — | Active RSM parameter adjustments |
| [RSMDCA](src/+nfx/RSMDCA.m) | — | Yes | — | [Complete direct RSM covariance](#relationships-that-need-external-checks) |
| [RSMDCB](src/+nfx/RSMDCB.m) | — | Yes | — | Direct RSM covariance blocks in supplied image order |
| [RSMECA](src/+nfx/RSMECA.m) | — | Yes | — | [Indexed indirect RSM covariance and unmodeled errors](#relationships-that-need-external-checks) |
| [RSMECB](src/+nfx/RSMECB.m) | — | Yes | — | Indirect RSM covariance and unmodeled errors |
| [RSMGGA](src/+nfx/RSMGGA.m) | — | Yes | — | Ground-to-image grid for one image section |
| [RSMGIA](src/+nfx/RSMGIA.m) | — | Yes | — | Grid sections in the original image domain |
| [RSMIDA](src/+nfx/RSMIDA.m) | — | Yes | — | [Replacement sensor model (RSM) identifiers and domains](README.md#replacement-sensor-models) |
| [RSMPCA](src/+nfx/RSMPCA.m) | — | Yes | — | Rational polynomial coefficients for one RSM section |
| [RSMPIA](src/+nfx/RSMPIA.m) | — | Yes | — | Polynomial sections in the original image domain |
| [S2EVPA](src/+nfx/S2EVPA.m) | — | Yes | — | Polynomial mapping stored pixels to engineering values |
| [SECTGA](src/+nfx/SECTGA.m) | — | Yes | — | Secondary target identification |
| [SECURA](src/+nfx/SECURA.m) | Yes | Yes | Yes | [Security document bytes and copied header fields](#security-documents) |
| [SENSRB](src/+nfx/SENSRB.m) | — | Yes | — | [Sensor metadata, time series, continuations and uncertainties](README.md#sensor-metadata-and-time-series) |
| [SNSPSB](src/+nfx/SNSPSB.m) | — | Yes | — | Source-scene sensor parameter sets |
| [SOURCB](src/+nfx/SOURCB.m) | — | Yes | — | Map source descriptions |
| [STDIDC](src/+nfx/STDIDC.m) | — | Yes | — | Standard image identifier |
| [STREOB](src/+nfx/STREOB.m) | — | Yes | — | Stereo mate identification and geometry |
| [SYSIDA](src/+nfx/SYSIDA.m) | Yes | Yes | Yes | Platform, payload and sensor identification |
| [TMINTA](src/+nfx/TMINTA.m) | Yes | — | — | Explicit time interval definitions for a motion collection |
| [USE00A](src/+nfx/USE00A.m) | — | Yes | — | Exploitation usability and [single-segment import handling](#commercial-metadata) |
| [XMLDCA](src/+nfx/XMLDCA.m) | Yes | Yes | Yes | [XML content, four descriptive subheader sizes and optional CRC-16](#xml-documents) |

## Lookup and editing

After [reading a file](READING.md#a-single-file), call the method named for
the tag on its owner. For a file with at least one image, this loop inspects
the first image's SENSRB records in insertion order without loading pixels.

```matlab
image = file.images(1);
for index = 1:image.treCount('SENSRB')
    [sensor, ok, status] = image.SENSRB(index);
    if ok
        disp(sensor.time_stamped_data)
    else
        disp(status.message)
    end
end
```

- `image.SENSRB()` selects the first logical occurrence. Use `image.SENSRB(index)`
  for the 1-based occurrence or `image.SENSRB(ID=attachmentID)` for a
  stable identity on that owner. A missing occurrence returns a fresh
  default scalar of the requested class, `ok=false` and `status.code='NotFound'`.
- `image.tre(index)` selects across tags. `disp(image.tre(1))` chooses the
  decoder automatically. `image.tre_records` exposes the physical records.
  For one detached payload, pass the `uint8` row **without** the 11-byte
  tag and length to a decoder such as `nfx.RPC00B.deserialize(payload)`.
- Field names use lowercase specification mnemonics. `+` captures a snapshot
  and typed retrieval returns an independent, editable copy. To replace a
  user-supplied record, [remove its ID and add the edited copy](README.md#inspecting-attached-tres).
  The replacement receives a new ID at the end of the attachment list.

## Placement and special handling

- **SENSRB** can span several physical records under one attachment ID.
  `image.SENSRB(index)` merges module 12 chunks by type in first-seen order,
  retaining sample order and duplicate timestamps. Separate attachments
  stay separate. For a detached group, use `nfx.SENSRB.deserializeRecords(records)`.
  See [continuation limits](README.md#sensor-metadata-and-time-series) and
  the [level-8 scanner velocity exception](README.md#known-sensrb-velocity-deviation).
- **J2KLRA** describes the original [NPJE or EPJE encoding](READING.md#jpeg2000).
  The image manages this record with ID zero. `image.J2KLRA()` returns an
  editable copy. Recompress the image to generate a new stored record.
- **FCRNSA** on a file or text segment requires `predict_corners` set to
  `'Y'` or `'N'`. Image placement also permits `'I'` and `'J'`.
- **CONTXA**, **FSYNWA** and **FASYWA** retain ordered child snapshots.
  Direct lookup examines one owner at a time. Use `getCONTXA`, `getFSYNWA`
  or `getFASYWA` for nested wrappers. A file exposes `FSYNWA()` for lookup,
  but placement requires image scope. Attach it to the image or use a
  permitted image context inside a file-level wrapper. FASYWA accepts
  ILLUMB and FREESA as known children. For the resolved image and file
  records, use `file.effectiveTREs(imageIndex, frameIndex)`. Resolve inherited
  metadata with [MIECollection.read](READING.md#a-complete-mie-collection) first.
- **ENGRDA**, **XMLDCA** and **SECURA** retain separate attachments for
  repeated occurrences. Their payloads remain distinct inside permitted
  frame and context wrappers.

Most concrete TREs have a physical payload ceiling of 99,985 bytes.
ATTPTA, NBLOCA, RSMDCA and SECURA allow up to 99,988 bytes. Individual
fields and counts can impose smaller limits. NFX derives `TRE_OVERFLOW`
DESs for oversized metadata areas. Overflow preserves the original owner
and does not increase a TRE's payload limit.

## Working with repeated fields

Use the class's entry factory to create the structure, then fill in its
mnemonic fields. NFX preserves entry order and derives the counts.
The attachment examples below assume an image that accepts the given TRE.

```matlab
point = nfx.REGPTC.pointsEntry();
point.pid = 'CONTROL1';
point.lon = -120;
point.lat = 35;
point.dix = 100;
point.diy = 200;
point.uniaah = 'M';
point.aah = 1.25;

registration = nfx.REGPTC(points=point);
image = image + registration;
[copy, found, status] = image.REGPTC();
```

## Engineering data

```matlab
entry = nfx.ENGRDA.entry('Temperature', single([280 281; 282 283]), 'K');
engineering = nfx.ENGRDA(resrc='Sensor A', redata=entry);
image = image + engineering;

for index = 1:image.treCount('ENGRDA')
    [engineering, found] = image.ENGRDA(index);
    if found
        [values, decoded] = nfx.ENGRDA.values( ...
            engineering.redata(1), single(0));
    end
end
```

`redata` is a homogeneous struct array. Its fields are `englbl`, `engmtxc`,
`engmtxr`, `engtyp`, `engdts`, `engdatu`, and `engdata`. Matrix sizes, label
lengths and symbol counts derive automatically. `engdata` always contains a
real `uint8` row in big-endian, row-major wire order. Entries can differ in shape,
element type and byte length without storing heterogeneous decoded objects.

Supply nonblank source and label text and a units code for each entry.
Use `NA` when units do not apply or `UD` (the default) for undefined units.
The conversion helpers support real integers, real single/double, complex
single and BCS character matrices (printable ASCII plus LF, FF and CR).
`values` takes a scalar prototype to fix the return type. When dimensions,
type or byte width disagree, the result is an empty matrix with the
prototype's class and complexity, and the success flag is false.
Unusual integer byte widths remain available as raw bytes.
The one-digit byte-width field cannot represent complex doubles.

With the examples on the MATLAB path, run
[`writeExtendedMetadata(folder)`](examples/writeExtendedMetadata.m) to write
a synthetic file with a polygon, XML with a checksum and typed engineering data.

## Commercial metadata

CSPROA has ten 12-byte fields (STDI-0002 Volume 1, Appendix D, Table D-5).
NFX writes 120 bytes for a new record. The reader also preserves the 121-byte
form with an extra blank after MARKANDFIX written by earlier NFX versions.

Two additional import exceptions retain the original metadata. PIAIMC
can contain an all-zero SATTRACK and USE00A can specify MAX_LP_SEG for a
single segment. New records follow the ordinary validation rules. Each
of these exceptions, including the older CSPROA layout, produces a warning
and makes metadata validation incomplete. Fixed-format decoders can
return `NoncanonicalPayload` for other unsupported numeric spellings.

## Quality and cloud images

Quality image support covers still masks with `icat='PIXQUAL'`,
`irep='NODISPLY'`, `imode='B'`, and native unsigned 8- or 16-bit pixels.
Temporal `PIXQUAL.M` segments remain unsupported. NFX checks the local
PIXQLA condition count when deriving automatic ABPP, including unused high
bits in an all-zero mask. The supported precision ranges are 2–8 bits for
`uint8` and 9–16 bits for `uint16`. Explicit
ABPP must cover the conditions. For PIXQLA inherited from file context,
supply an explicit ABPP that covers those conditions.

PIXQLA associations use image display levels. A mask may have full image
dimensions or one compact row or column. Band counts must
match the associated images or equal one. Wavelengths follow Appendix AA's
association rules. NFX compares wavelengths at the precision of the six-byte
`ISUBCAT` field. Masks retain aligned acquisition and coordinate metadata.
Binary packed samples, signed samples, wider types and LUTs remain outside
the supported quality image layouts.

Cloud images use `icat='CLOUD'`, `irep='MONO'` or `'NODISPLY'`, one `uint8`
band and `abpp=8`. `isubcat_text='CLDPCT'` selects percentage values 0–100. Blank
`isubcat_text` selects binary values 0/255. Both support 253 for fill and
254 for unknown. Use either a numeric `isubcat` wavelength
or a literal category for each band.
ILOC expresses `[origin_line origin_sample] - 1` in the supported display
coordinate layout. NFX supports NC or the documented lossless C8 profiles.

NFX validates local numeric cloud references, which must identify base
images (`ialvl=0`). Named references can refer to external imagery.
Source selection, actual cloud classification, motion
timestamp associations and whether a supplied grid was previously chipped
remain the data provider's responsibility. CSCCGA support does not certify
the entire CCIS product workflow.

## Polygon and document boundaries

### GeoSDE polygons

BNDPLC validates non-touching simple rings with clockwise exteriors and
alternating nested holes. Geographic validation uses unwrapped longitude
and latitude in a local coordinate plane, with ring spans below 180 degrees.
It does not perform ellipsoidal/geodesic or polar topology. Rings in
metres require PRJPSB. Coordinate transformations and complete GeoSDE
product validation remain outside scope.

NFX implements all 15 TREs in Appendix P (April 2024), including
GEOPSB, PRJPSB, GRDPSB, GEOLOB, MAPLOB, REGPTB, REGPTC, BNDPLB, BNDPLC,
ACCPOB, ACCHZB, ACCVTB, SNSPSB, SOURCB and FACCBB. The
[field and association rules](#field-and-association-rules) describe
additional limits.

BNDPLC decoding accepts the variable decimal and exponent coordinate
formats allowed by Table P-9a, footnote 2. Original attached payloads remain
unchanged when read and written. Serializing a separately decoded object
uses NFX's numeric formatting.

```matlab
rings = struct('lon', [-123 -123 -122 -122], ...
               'lat', [45 46 46 45], 'height', []);
polygon = nfx.BNDPLC(rings);
image = image + nfx.GEOPSB() + polygon;
[editable, ok, status] = image.BNDPLC();
```

Use an existing file-level GEOPSB when present, since Appendix P prohibits
simultaneous file-level and image-level coordinate references. Supply empty
heights for 2-D rings or one height per vertex for 3-D rings. Counts and
payload lengths derive automatically from the supplied arrays.

### XML documents

XMLDCA retains its original XML-related content encoding. NFX validates the
container, descriptive fields and supplied checksum. It does not interpret
the XML application schema. `updateCRC()` computes the STANAG 7023 CRC-16
(polynomial 0x8005, initial zero, MSB first, no reflection or final XOR).

### Security documents

SECURA supports the unclassified NITF 2.1 header subset. The copied date
must match the file FDT. SECFLDS must exactly match the owner's 167 security
bytes, including any supported system and handling codes, followed by 40 zero
bytes (STDI-0002 Volume 1, Appendix AI). NFX does not update copies on edits.
If an image or text segment has SECURA, the file header needs SECURA too.
The security document, including any supplied GZIP stream, is preserved as
bytes. XML/GZIP parsing and registered security-schema validation are
external. `SecurityDocumentUnchecked` therefore makes `report.complete` and
`status.metadata_complete` false, while valid envelope data can be written.
The envelope check provides no security-policy certification.

## Validation boundaries

A concrete class checks its fields and supported encoding. To check
relationships between records, validate the containing file. Inspect
`report.valid` for errors, `report.complete` for skipped checks and
`report.issues` for details. After a read, inspect `status.metadata_complete`
even when `ok` is true. [Deferred pixels](READING.md#read-pixels-when-needed)
can leave validation incomplete even when metadata checks pass. Strict SNIP
validation requires complete metadata.

### Relationships that need external checks

In a file, the following cases produce `TREContextUnchecked` and set
`report.complete` and `status.metadata_complete` to false. Other applicable
checks still run, including file-level SECURA and GEOPSB prerequisites.

| Tag or condition | What remains unchecked |
| --- | --- |
| ATTPTA | Referenced image identities and point bounds |
| BCHIPA | Coverage of a complete series and its relationships to other images. NFX retains formulas as text and leaves splitting and assembly to the caller. |
| CCINFA with detail bytes | XML schemas or GZIP content inside the preserved bytes |
| CSEPHA | Complete ephemeris series and product-specific sample requirements |
| CSPROA, PIAIMC or USE00A with [import exceptions](#commercial-metadata) | Conformance of those imported values to the ordinary field rules |
| J2KLRB | Consistency with the associated JPEG 2000 codestream |
| NBLOCA | Supplied offsets into the compressed frame stream |
| PIXMTA | Associated image dimensions and band relationships |
| RSMAPA, RSMDCA and RSMECA | Full model and cross-image relationships for these layouts |

The three RSM layouts above still check their parameter indexing, coordinate
frames and covariance fields where applicable. RSMECA requires positive
definite subgroup covariance and positive semidefinite unmodeled covariance
before and after encoding. See [RSM sets](README.md#replacement-sensor-models)
for the other model layouts.

IOMAPA and S2EVPA describe conversions. NFX leaves the pixel values as
supplied. S2EVPA checks image band bounds, overlapping ranges and conflicting
BANDSB or PIXMTA transformations, including wrapped metadata. Encoding
a TRE does not run a sensor model or implement an image codec.

### Field and association rules

- Each SECTGA needs a designator or BE identifier. EXOPTA and EXPLTB
  `n_sec` counts must match the effective secondary targets. The physical
  file can contain up to 250 SECTGA records. In overlapping frame contexts
  SECTGA records combine and later USE00A records override earlier ones.
- REGPTB and REGPTC require unique point identifiers after ten-byte padding.
- MITOCA uses one component identifier width and index type for each
  payload. Component identifiers must be distinct. A look index of `NaN`
  omits the ID and corners, while zero retains the four corners. Appendix O,
  section O.4.1.6 permits hyphens for missing coordinates. A nonzero volume
  composite index requires zero-based corner offsets inside the specified
  rows and columns.
- In SNSPSB and SOURCB, an empty polygon list omits the polygons. Each
  declared polygon has 4 to 999 points. The first and last point may
  coincide. SNSPSB band and auxiliary IDs are unique within each original
  scene. SOURCB false origins are unsigned integer metres. A grid zone may
  be negative. A grid name or nonzero zone requires a grid code. See
  Appendix P, Tables P-13 and P-14, and the [BNDPLC rules](#polygon-and-document-boundaries).
- CSSFAA prints seven-byte offsets with range examples that need more
  bytes. NFX validates `oppoff_x`, `oppoff_y` and `oppoff_z` as seven-character
  signed decimal strings. NUM_BANDS uses one byte, consistent with the
  published payload formula and the earlier NCDRD table.
- PRJPSB uses an 80-byte PRN, consistent with its base payload length and
  published product examples. The appendix's three-byte entry conflicts
  with both. PIAPEB preserves DOB in the printed eight-digit `CCMMDDYY`
  layout without reinterpreting it as `YYYYMMDD`.

## Remaining definitions

NFX preserves [unknown TREs](READING.md#unknown-tres) as opaque records.
You can inspect the tag and payload, rewrite them unchanged or remove the
attachment. The five-digit length field permits up to 99,999 bytes. NFX
reports `UnknownTRE` and incomplete metadata validation. Malformed framing,
invalid overflow references and malformed known records still fail reading.

The reference set includes the July 2025 STDI-0002 Fundamentals workbook
and individual appendices. The [catalog](#catalog) covers the classes in
this checkout. It makes no claim of exhaustive registry coverage. Draft
vector extensions are outside scope.

| Group | Tags without concrete classes | Missing prerequisite |
| --- | --- | --- |
| DPPDB | IMASDA, IMCBDA, IMRFCA, MSDIRA, PPRSDA, PRADAA, PRADRA, PSUPDA, PTPRAA, RGRDRA, SEGSPA, SISDDA, SSDPDA | An authorized MIL-PRF-89034 definition. The referenced revision has distribution statement C. |
| Native XML | FRMSGA, ILLUMA, SODDXA, SORBXA | Imported ISM/IC-ID/IC-ARH schemas and a schema-aware editable XML implementation |
| Unresolved definitions | FIRELA, RSMIDC | An authoritative layout. NFX does not infer an RSMIDA alias for RSMIDC. |

## Verification and compatibility

The [MATLAB test guide](tests/README.md) covers independent field bytes,
malformed inputs, binary byte order, nested conditions, typed lookups,
removal, wrapper placement and file round trips. The [MATLAB guide](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-MATLAB-Guide.pdf#page=30)
also lists the concrete classes and owner methods for version 1.0.0.

NFX uses typed accessors, homogeneous serialized records and applicable
`%#codegen` annotations. The [portable Coder kit](CODER_TESTS.md) includes
an `engineering` probe for varying ENGRDA types and lengths. Compiled
compatibility and execution on MATLAB R2023b remain unverified.

## Reference notes

The implementation uses the STDI-0002 appendices for the individual tags,
including Volume 1 appendices E (2025-02), N, P (2024-04), AA (2022-10),
AE, AI and AV (2024-06). The
[NGA technical-board page](https://gwg.nga.mil/gwg/focus-groups/NITFS_Technical_Board_(NTB).html)
links to the standards registry. The
[DLA specification listing](https://quicksearch.dla.mil/qsDocDetails.aspx?ident_number=206235)
identifies the controlled DPPDB revision. CSSFAA's field widths are
also recorded in Table 3.7-1 of the
[2010 NCDRD](https://csda-maxar-pdfs.s3.amazonaws.com/NCDRD_18February2010.pdf).
The PRJPSB width is corroborated by Table 7-3 of the
[ASNARO-2 Product Guide](https://jeoss.co.jp/asnaro2/images/ASNARO-2-Product-Guide_icon_202110_EN.pdf).
