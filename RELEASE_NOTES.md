# NFX 1.0.0

NFX is a MATLAB library for reading, creating and editing NITF 2.1
files. The first stable release includes a standalone C++17 image
decoder and optional Windows accelerators. The MATLAB reader and
uncompressed writer work with base MATLAB.

## Choose a download

| File | Choose it for |
| --- | --- |
| [NFX-1.0.0.mltbx](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0.mltbx) | Recommended MATLAB installation with examples and seven manuals |
| [NFX-1.0.0-source.zip](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0-source.zip) | The same MATLAB library and documentation plus C++17 sources, standalone native tests and build tools |
| [NFX-1.0.0-win64.zip](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-1.0.0-win64.zip) | Optional Windows acceleration for either installation |

GitHub's automatic source archives contain the repository checkout.
For the packaged source with manuals, use **NFX-1.0.0-source.zip** above.

1. Check the file against [SHA256SUMS](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/SHA256SUMS).
   In PowerShell, run `Get-FileHash -Algorithm SHA256 -LiteralPath .\NFX-1.0.0.mltbx`
   or substitute the file you downloaded.
2. Open the toolbox in MATLAB and choose Install. Alternatively, extract
   the source ZIP and use Home, Set Path, Add Folder to add only `src`.
3. Run `which nfx.File -all` to check for duplicate copies.
   `nfx.version()` should return `'1.0.0'`. Run `examples/nfxGettingStarted.m`
   in the Editor to verify 24 samples without external data.

**Upgrading from the candidate** — Close sessions using the old copy.
Replace version `0.99.0.1` in Add-On Manager with `1.0.0`, or switch
the source path to the new folder. Replace any previous accelerators
with the matching win64 download. The public API is unchanged.

## Highlights

- Open a file with `[file, ok, status] = nfx.File.read(path)`. Inspect
  headers, TREs, text and data extensions before loading pixels. Request
  a region with `readRegion`, retain specific segments with
  `readSegment` or use `readAll=true` for a full read.
- Inspect a typed TRE with `[sensor, found] = file.images(1).SENSRB()`.
  Logical access joins recognized continuations. Physical records remain
  available for inspection. Unsupported TRE payloads can be preserved
  or removed.
- Create or edit supported unclassified NITF 2.1 files. Use explicit
  validation and check the returned diagnostics. The MATLAB and native
  guides describe supported metadata, pixel layouts and profile limits.
- Test the same read using `Backend="matlab"` and, with the optional
  accelerator installed, `Backend="native"`. Keep original NITF files
  available for deferred reads and long-term storage.

## Windows accelerators

Extract the win64 ZIP to its own folder. Add its `src` folder alongside
the library's `src` using Set Path. With `[v, g] = nfx.version()`, check
that both `g.reader.version` and `g.openjpeg.version` match `v` and that
both gateways are available. Remove the accelerator path and restart
MATLAB to return to source-only use. Keep previous versions off the path.

The reader uses libjpeg-turbo 3.2.2 and OpenJPEG 2.5.4. The in-memory
JPEG2000 adapter uses OpenJPEG 2.5.4. See [third-party notices](THIRD_PARTY_NOTICES.md).
This software is based in part on the work of the Independent JPEG Group.

## Qualification and limits

- Tested on one Windows x64 host with MATLAB R2026a Update 4.
  R2023b is the minimum target. Other MATLAB releases, other platforms
  and licensed MATLAB Coder compilation remain unverified.
- The evidence covers public NITF products including WorldView-2,
  independently generated codec examples, simulations and derived
  controls. The [coverage manual](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Coverage.pdf)
  lists the measured test selections.
  The software supports the documented subset of NITF 2.1.
- C5 and M5 are read formats. New JPEG2000 encoding requires the
  optional Windows OpenJPEG executable or MEX. Supported lossless
  NPJE and EPJE configurations and the selected SNIP profile have
  separate limits. No independent certification is claimed.
- The documented SENSRB level-8 scanner exception allows an absent
  velocity module for pushbroom and whiskbroom imagery. Check the
  MATLAB guide when strict profile compliance is required.
- [NFX Web 0.1.0](https://github.com/mdegan2020/NFX/tree/v1.0.0/web)
  is versioned separately. Download its [metadata reader guide](https://github.com/mdegan2020/NFX/releases/download/v1.0.0/NFX-Web.pdf).
  The three packages contain no Web runtime or test imagery.

See the [changelog](CHANGELOG.md) for the main changes.
