# NFX 1.0.0-rc.1

This candidate is available for review. In MATLAB, `nfx.version()` returns
`'1.0.0-rc.1'`. Add-On Manager displays **0.99.0.1** because R2026a
requires a numeric version. The toolbox identifier stays the same for
updates. The first stable version remains pending review.

## Choose a download

| File | Choose it for |
| --- | --- |
| `NFX-1.0.0-rc.1.mltbx` | Add-On Manager installation, examples and seven manuals |
| `NFX-1.0.0-rc.1-source.zip` | The same MATLAB library and documentation plus C++17 sources, standalone native tests and build tools |
| `NFX-1.0.0-rc.1-win64.zip` | Optional Windows acceleration for either installation |

Check the downloaded file against `SHA256SUMS` with
`Get-FileHash -Algorithm SHA256 -LiteralPath <file>` in PowerShell.
Choose either the toolbox or the source distribution. Open the toolbox
in MATLAB or extract the source ZIP and use Home, Set Path, Add Folder
to add only `src`. Run `examples/nfxGettingStarted.m` in the Editor.
The example verifies 24 samples without external data. Run
`which nfx.File -all` to check for duplicate copies.

## What to try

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

- The qualification host runs MATLAB R2026a Update 4 on Windows x64.
  R2023b is the minimum target. Execution on R2023b, other platforms
  and licensed MATLAB Coder compilation remain unverified. The ordinary
  MATLAB reader and NC writer need no external codecs or compiler.
- The evidence covers public NITF products including WorldView-2,
  independently generated codec examples, simulations and derived
  controls. See the coverage manual for the measured test selections.
  The software supports the documented subset of NITF 2.1.
- C5 and M5 are read formats. New JPEG2000 encoding requires the
  optional Windows OpenJPEG executable or MEX. Supported lossless
  NPJE and EPJE configurations and the selected SNIP profile have
  separate limits. No independent certification is claimed.
- The documented SENSRB level-8 scanner exception allows an absent
  velocity module for pushbroom and whiskbroom imagery. Check the
  MATLAB guide when strict profile compliance is required.
- NFX Web 0.1.0 is a separate distribution. These downloads carry
  no Web runtime, test imagery or private reference documents.

See the [changelog](CHANGELOG.md) for the main changes.
