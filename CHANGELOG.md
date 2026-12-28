# NFX changelog

## 1.0.0

Released 28 December 2026. This is the first stable release of NFX.

- Promoted the reviewed MATLAB and C++17 APIs without interface changes.
  The library, both Windows gateways and Add-On Manager report `1.0.0`.
- Published the MATLAB installer, source ZIP, optional Windows
  accelerators, eight PDF manuals and SHA-256 checksums.

See the [release notes](RELEASE_NOTES.md) for installation, upgrade
instructions and qualification limits. NFX Web retains version 0.1.0.

## 1.0.0-rc.1

First release candidate for the MATLAB library and optional native reader.

- Added NITF 2.1 file, image, text and data extension construction,
  validation and writing. Structural fields derive from the content.
- Added deferred, selected, region and full reads, bounded resource
  options, and diagnostics with file offsets and segment context.
- Added typed TRE snapshots and lookup, ordered continuation handling,
  overflow support and preservation of unrecognized TREs. Supported
  profiles include sensor metadata, RSM, GLAS/GFM, selected spectral
  constraints and motion collections.
- Added standalone C++17 decoding, optional Windows MEX acceleration
  for NC, C5, M5 and C8, and in-memory lossless JPEG2000 encoding.
  The MATLAB decoder remains available independently.
- Defined the public 1.x source compatibility policy and aligned
  MATLAB, linked native and gateway version reporting.
- Added an installer, source archive, separate Windows accelerators,
  example, MATLAB completion metadata and measured user, build,
  requirements, coverage and test manuals.

[Candidate notes](https://github.com/mdegan2020/NFX/blob/v1.0.0-rc.1/RELEASE_NOTES.md)
describe the original review build.
